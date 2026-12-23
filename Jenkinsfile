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
            when {
                expression { params.DEPLOY_ACTION == 'deploy' }
            }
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

        stage('Pre-Destroy Cleanup') {
            when {
                expression { params.DEPLOY_ACTION == 'destroy' }
            }
            environment {
                AWS_ACCESS_KEY_ID     = credentials('jenkins_aws_access_key_id')
                AWS_SECRET_ACCESS_KEY = credentials('jenkins_aws_secret_access_key')
                AWS_DEFAULT_REGION    = 'us-west-2'
            }
            steps {
                dir('terraform-eks') {
                    sh '''
                        # 1. Get VPC ID from Terraform state (if still exists)
                        VPC_ID=$(terraform output -raw vpc_id 2>/dev/null || true)
                        
                        if [ -n "$VPC_ID" ]; then
                            echo "Cleaning up residual resources in VPC: $VPC_ID"
                            
                            # 2. Delete residual ENIs (detached state, left by VPC CNI)
                            ENI_IDS=$(aws ec2 describe-network-interfaces \
                                --filters "Name=vpc-id,Values=$VPC_ID" "Name=status,Values=available" \
                                --query 'NetworkInterfaces[].NetworkInterfaceId' --output text 2>/dev/null || true)
                            for eni in $ENI_IDS; do
                                echo "Deleting ENI: $eni"
                                aws ec2 delete-network-interface --network-interface-id $eni || true
                            done
                            
                            # 3. Delete EKS cluster security group (eks-cluster-sg-*)
                            SG_IDS=$(aws ec2 describe-security-groups \
                                --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=eks-cluster-sg-*" \
                                --query 'SecurityGroups[].GroupId' --output text 2>/dev/null || true)
                            for sg in $SG_IDS; do
                                echo "Deleting security group: $sg"
                                aws ec2 delete-security-group --group-id $sg || true
                            done
                            
                            # 4. Delete k8s-elb-* security groups (left by Load Balancer Controller)
                            ELB_SG_IDS=$(aws ec2 describe-security-groups \
                                --filters "Name=vpc-id,Values=$VPC_ID" "Name=group-name,Values=k8s-elb-*" \
                                --query 'SecurityGroups[].GroupId' --output text 2>/dev/null || true)
                            for sg in $ELB_SG_IDS; do
                                echo "Deleting ELB security group: $sg"
                                aws ec2 delete-security-group --group-id $sg || true
                            done
                        fi
                    '''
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
                AWS_DEFAULT_REGION    = 'us-west-2'
            }
            steps {
                dir('terraform-eks') {
                    sh '''
                        terraform init
                        
                        # Try destroy with lock timeout
                        terraform destroy -auto-approve -lock-timeout=5m || {
                            echo "Destroy failed, attempting to clear stale lock..."
                            
                            # Extract lock ID from error output (if any)
                            # Or directly delete S3 lock file
                            aws s3 rm "s3://microservice-tfstate-537124952502/eks/online-boutique/terraform.tfstate.tflock" || true
                            
                            echo "Retrying destroy..."
                            terraform destroy -auto-approve -lock-timeout=5m
                        }
                    '''
                }
            }
            post {
                failure {
                    echo "Pipeline failed. If this was a destroy operation, a stale state lock may remain."
                    echo "Run manually: aws s3 rm s3://microservice-tfstate-537124952502/eks/online-boutique/terraform.tfstate.tflock"
                }
            }
        }                                          
    }               
}