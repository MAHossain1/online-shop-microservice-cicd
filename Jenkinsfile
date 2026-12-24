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

        stage('Setup Argo CD') {
            when {
                expression { params.DEPLOY_ACTION == 'deploy' }
            }
            environment {
                AWS_ACCESS_KEY_ID     = credentials('jenkins_aws_access_key_id')
                AWS_SECRET_ACCESS_KEY = credentials('jenkins_aws_secret_access_key')
                AWS_DEFAULT_REGION    = 'us-west-2'
            }
            steps {
                sh '''
                    # Install AWS CLI to /tmp (avoid workspace permission issues)
                    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "/tmp/awscliv2.zip"
                    unzip -q /tmp/awscliv2.zip -d /tmp
                    /tmp/aws/install --update -i /tmp/aws-cli -b /tmp
                    export PATH="/tmp:$PATH"
                    
                    # Install kubectl to /tmp
                    curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
                    chmod +x kubectl
                    mv kubectl /tmp/
                    export PATH="/tmp:$PATH"
                    
                    aws eks update-kubeconfig --name staging-my-eks-cluster --region us-west-2
                    
                    kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
                    kubectl apply -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
                    kubectl wait --for=condition=available deployment/argocd-server -n argocd --timeout=300s
                    kubectl apply -f https://raw.githubusercontent.com/MAHossain1/online-shop-microservice-cicd/main/application.yaml
                '''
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
                    sh '''
                        rm -rf gitops-tmp
                        git clone https://${GIT_USER}:${GIT_PASS}@github.com/MAHossain1/online-shop-microservice-cicd.git gitops-tmp
                        cd gitops-tmp
                        
                        # Retry loop for push race
                        for i in 1 2 3 4 5; do
                            git pull --rebase origin main && break
                            sleep 2
                        done
                        
                        sed -i 's|image: arman04/frontend:.*|image: arman04/frontend:${BUILD_NUMBER}|' dev/config.yaml
                        git add dev/config.yaml
                        git config user.name "Jenkins"
                        git config user.email "jenkins@local"
                        git commit -m "chore: update frontend to ${BUILD_NUMBER}" || echo "No changes to commit"
                        
                        # Retry push on non-fast-forward
                        for i in 1 2 3 4 5; do
                            if git push origin main; then
                                break
                            fi
                            echo "Push failed, retrying after rebase..."
                            git pull --rebase origin main
                            sleep 2
                        done
                    '''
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
                sh '''
                    # 1. Get VPC ID from Terraform state (if still exists)
                    cd terraform-eks
                    VPC_ID=$(terraform output -raw vpc_id 2>/dev/null || true)
                    cd ..
                    
                    if [ -n "$VPC_ID" ]; then
                        echo "Cleaning up orphaned resources in VPC: $VPC_ID"
                        
                        # 2. Delete all LoadBalancer type Services (let cloud controller clean up ELB and SG)
                        kubectl delete svc --all-namespaces \
                            --field-selector spec.type=LoadBalancer \
                            --wait --timeout=5m || true
                        
                        # 3. Wait for ELB cleanup
                        sleep 60
                        
                        # 4. Fallback: force delete residual Classic ELB
                        for elb in $(aws elb describe-load-balancers \
                            --query "LoadBalancerDescriptions[?VPCId=='$VPC_ID'].LoadBalancerName" \
                            --output text 2>/dev/null); do
                            echo "Deleting orphaned ELB: $elb"
                            aws elb delete-load-balancer --load-balancer-name "$elb" || true
                        done
                        
                        # 5. Fallback: force delete k8s-elb-* security groups
                        for sg in $(aws ec2 describe-security-groups \
                            --filters "Name=vpc-id,Values=$VPC_ID" \
                            --query "SecurityGroups[?starts_with(GroupName, 'k8s-elb-')].GroupId" \
                            --output text 2>/dev/null); do
                            echo "Deleting orphaned SG: $sg"
                            aws ec2 delete-security-group --group-id "$sg" || true
                        done
                        
                        # 6. Fallback: force delete k8s-traffic-* / k8s-* security groups (LBC created)
                        for sg in $(aws ec2 describe-security-groups \
                            --filters "Name=vpc-id,Values=$VPC_ID" \
                            --query "SecurityGroups[?starts_with(GroupName, 'k8s-')].GroupId" \
                            --output text 2>/dev/null); do
                            echo "Deleting LBC SG: $sg"
                            aws ec2 delete-security-group --group-id "$sg" || true
                        done
                        
                        # 7. Delete residual ENIs (in available state)
                        for eni in $(aws ec2 describe-network-interfaces \
                            --filters "Name=vpc-id,Values=$VPC_ID" "Name=status,Values=available" \
                            --query 'NetworkInterfaces[].NetworkInterfaceId' \
                            --output text 2>/dev/null); do
                            echo "Deleting orphaned ENI: $eni"
                            aws ec2 delete-network-interface --network-interface-id "$eni" || true
                        done
                    fi
                '''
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