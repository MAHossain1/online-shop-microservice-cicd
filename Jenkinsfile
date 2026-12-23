pipeline {
    agent any

    parameters {
        choice(
            name: 'VERSION',
            choices: ['1.0.0', '1.1.0', '1.2.0'],
            description: 'Application version'
        )
         choice(
            name: 'DEPLOY_ACTION',
            choices: ['deploy', 'destroy'],
            description: 'Select action: deploy or destroy infrastructure'
        )
    }


    stages {
        stage('Checkout Source') {
            steps {
                dir('microservices-demo') {
                    git url: 'https://github.com/MAHossain1/microservices-demo.git',
                        branch: 'master'
                }
            }
        }

        stage('Build Frontend Image') {
            when {
                expression { params.DEPLOY_ACTION == 'deploy' }
            }
            steps {
                sh """
                    docker build \
                        -f ${WORKSPACE}/microservices-demo/src/frontend/Dockerfile \
                        -t arman04/frontend:${BUILD_NUMBER} \
                        ${WORKSPACE}/microservices-demo/src/frontend
                """
            }
        }

        stage('Push Images to Registry') {
            when {
                expression { params.DEPLOY_ACTION == 'deploy' }
            }
            steps {
                script {
                    withCredentials([
                        usernamePassword(
                            credentialsId: 'docker-hub-repo',
                            usernameVariable: 'DOCKER_USER',
                            passwordVariable: 'DOCKER_PASS'
                        )
                    ]) {
                        sh """
                            echo \$DOCKER_PASS | docker login -u \$DOCKER_USER --password-stdin
                            
                            # Push backend
                            docker push arman04/frontend:${BUILD_NUMBER}
                        """
                    }
                }
            }
            post {
                success {
                    echo """
                    ✅ Images pushed successfully!
                    📦 Frontend: arman04/frontend:${BUILD_NUMBER}
                    """
                }
            }
        }
        
        stage('Provision EKS Cluster') {
            when {
                expression { params.DEPLOY_ACTION == 'deploy' }
            }
            environment {
                AWS_ACCESS_KEY_ID     = credentials('jenkins_aws_access_key_id')
                AWS_SECRET_ACCESS_KEY = credentials('jenkins_aws_secret_access_key')
            }
            steps {
                dir('terraform-eks') {
                    sh '''
                        terraform init
                        terraform validate
                        terraform plan -out=tfplan
                        terraform apply -auto-approve tfplan
                    '''
                }
            }
        }

        stage('Update GitOps Repo') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'github-credential',
                    usernameVariable: 'GIT_USER',
                    passwordVariable: 'GIT_PASS'
                )]) {
                    sh """
                        rm -rf gitops-tmp
                        git clone https://\${GIT_USER}:\${GIT_PASS}@github.com/MAHossain1/online-shop-microservice-cicd.git gitops-tmp
                        cd gitops-tmp
                        git pull --rebase origin main
                        sed -i 's|image: arman04/frontend:.*|image: arman04/frontend:${BUILD_NUMBER}|' dev/config.yaml
                        git add dev/config.yaml
                        git config user.name "Jenkins"
                        git config user.email "jenkins@local"
                        git commit -m "chore: update frontend to ${BUILD_NUMBER}"
                        git push origin main
                    """
                }
            }
        }  


        stage('Destroy Infrastructure') {
            when {
                expression { params.DEPLOY_ACTION == 'destroy' }
            }
            environment {
                AWS_ACCESS_KEY_ID     = credentials('jenkins_aws_access_key_id')
                AWS_SECRET_ACCESS_KEY = credentials('jenkins_aws_secret_access_key')
            }
            steps {
                dir('terraform-eks') {
                    sh '''
                        terraform init
                        terraform destroy -auto-approve
                    '''
                }
            }
        }                                           
    }               
}