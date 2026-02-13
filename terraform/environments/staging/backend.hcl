########################################
# Staging Backend Configuration
########################################
bucket         = "enterprise-cicd-tfstate-staging"
key            = "infrastructure/terraform.tfstate"
region         = "ap-northeast-1"
dynamodb_table = "terraform-state-lock-staging"
encrypt        = true
