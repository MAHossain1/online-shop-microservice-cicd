terraform {
  backend "s3" {
    bucket       = "microservice-tfstate-537124952502"
    key          = "eks/online-boutique/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}