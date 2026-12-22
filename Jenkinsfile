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
    }               
}