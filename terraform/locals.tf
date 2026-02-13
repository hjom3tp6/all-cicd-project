########################################
# Local Values & Common Tags
########################################

locals {
  name_prefix = "${var.project_name}-${var.environment}"

  common_tags = merge(
    {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
      Team        = var.team
      CostCenter  = var.cost_center
      GitRepo     = "enterprise-cicd-infra"
    },
    var.extra_tags
  )

  # Blue-Green deployment color determination
  # This is toggled by a Terraform variable or workspace
  active_color  = "blue"
  standby_color = "green"

  # Environment-specific sizing
  is_production = var.environment == "production"
  is_staging    = var.environment == "staging"
}
