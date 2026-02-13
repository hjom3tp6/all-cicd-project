########################################
# Provider Configuration
########################################

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }

  # Enterprise: Assume role for cross-account access
  # assume_role {
  #   role_arn     = "arn:aws:iam::${var.target_account_id}:role/TerraformExecutionRole"
  #   session_name = "TerraformSession"
  # }
}

# Secondary region provider for DR
provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = local.common_tags
  }
}

# Kubernetes provider - configured after EKS cluster creation
provider "kubernetes" {
  host                   = try(module.eks[0].cluster_endpoint, "")
  cluster_ca_certificate = try(base64decode(module.eks[0].cluster_ca_certificate), "")

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", try(module.eks[0].cluster_name, "")]
  }
}

# Helm provider for Kubernetes package management
provider "helm" {
  kubernetes {
    host                   = try(module.eks[0].cluster_endpoint, "")
    cluster_ca_certificate = try(base64decode(module.eks[0].cluster_ca_certificate), "")

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", try(module.eks[0].cluster_name, "")]
    }
  }
}
