########################################
# Terraform Remote Backend Configuration
# S3 + DynamoDB for State Locking
########################################

# NOTE: Backend config is partially configured.
# Use -backend-config or backend config files per environment:
#   terraform init -backend-config=environments/dev/backend.hcl
#
# Example backend.hcl:
#   bucket         = "company-terraform-state-dev"
#   key            = "infrastructure/terraform.tfstate"
#   region         = "ap-northeast-1"
#   dynamodb_table = "terraform-state-lock-dev"
#   encrypt        = true
#   kms_key_id     = "alias/terraform-state-key"

terraform {
  backend "s3" {
    # Partial configuration - values provided via backend config files
    # This ensures environment isolation and prevents state corruption
  }
}
