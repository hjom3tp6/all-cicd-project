########################################
# Root Outputs
########################################

# ─── VPC ────────────────────────────────────────────────
output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "Public subnet IDs"
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "Private subnet IDs"
  value       = module.vpc.private_subnet_ids
}

output "database_subnet_ids" {
  description = "Database subnet IDs"
  value       = module.vpc.database_subnet_ids
}

# ─── ALB ────────────────────────────────────────────────
output "alb_dns_name" {
  description = "ALB DNS name"
  value       = module.alb.alb_dns_name
}

output "react_app_blue_target_group_arn" {
  description = "React app Blue target group ARN"
  value       = module.alb.react_app_blue_tg_arn
}

output "react_app_green_target_group_arn" {
  description = "React app Green target group ARN"
  value       = module.alb.react_app_green_tg_arn
}

output "trading_app_blue_target_group_arn" {
  description = "Trading app Blue target group ARN"
  value       = module.alb.trading_app_blue_tg_arn
}

output "trading_app_green_target_group_arn" {
  description = "Trading app Green target group ARN"
  value       = module.alb.trading_app_green_tg_arn
}

# ─── EC2 ASG ───────────────────────────────────────────
output "react_app_asg_name" {
  description = "React app ASG name"
  value       = module.react_app.asg_name
}

output "trading_app_asg_name" {
  description = "Trading app ASG name"
  value       = module.trading_app.asg_name
}

# ─── EKS ────────────────────────────────────────────────
output "eks_cluster_name" {
  description = "EKS cluster name"
  value       = var.enable_eks ? module.eks[0].cluster_name : "N/A"
}

output "eks_cluster_endpoint" {
  description = "EKS cluster endpoint"
  value       = var.enable_eks ? module.eks[0].cluster_endpoint : "N/A"
  sensitive   = true
}

output "eks_cluster_kubeconfig_command" {
  description = "Command to update kubeconfig"
  value       = var.enable_eks ? "aws eks update-kubeconfig --name ${module.eks[0].cluster_name} --region ${var.aws_region}" : "EKS not enabled"
}

# ─── RDS ────────────────────────────────────────────────
output "rds_endpoint" {
  description = "RDS endpoint"
  value       = module.rds.endpoint
  sensitive   = true
}

output "rds_read_replica_endpoints" {
  description = "RDS read replica endpoints"
  value       = module.rds.read_replica_endpoints
  sensitive   = true
}

output "rds_instance_id" {
  description = "RDS instance identifier"
  value       = module.rds.instance_id
}

# ─── Security ──────────────────────────────────────────
output "kms_key_arns" {
  description = "KMS key ARNs used for encryption"
  value = {
    ebs = module.security.ebs_kms_key_arn
    rds = module.security.rds_kms_key_arn
    eks = module.security.eks_kms_key_arn
  }
}
