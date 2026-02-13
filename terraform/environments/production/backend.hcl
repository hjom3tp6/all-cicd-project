########################################
# Production Backend Configuration
########################################
bucket         = "enterprise-cicd-tfstate-production"
key            = "infrastructure/terraform.tfstate"
region         = "ap-northeast-1"
dynamodb_table = "terraform-state-lock-production"
encrypt        = true
kms_key_id     = "alias/terraform-state-key-prod"
