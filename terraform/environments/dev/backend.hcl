########################################
# Dev Backend Configuration
########################################
bucket         = "enterprise-cicd-tfstate-dev"
key            = "infrastructure/terraform.tfstate"
region         = "ap-northeast-1"
dynamodb_table = "terraform-state-lock-dev"
encrypt        = true
