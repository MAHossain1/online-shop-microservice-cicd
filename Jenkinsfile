pipeline {
    agent any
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
    }               
}