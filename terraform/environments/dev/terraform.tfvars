########################################
# Dev Environment Configuration
# Cost-optimized, single AZ NAT
########################################

environment    = "dev"
aws_region     = "ap-northeast-1"
aws_account_id = "111111111111" # Replace with actual dev account ID

# ─── Networking ─────────────────────────────────────────
vpc_cidr              = "10.10.0.0/16"
availability_zones    = ["ap-northeast-1a", "ap-northeast-1c"]
public_subnet_cidrs   = ["10.10.1.0/24", "10.10.2.0/24"]
private_subnet_cidrs  = ["10.10.11.0/24", "10.10.12.0/24"]
database_subnet_cidrs = ["10.10.21.0/24", "10.10.22.0/24"]

# ─── React App (smaller instances) ─────────────────────
react_app_instance_type    = "t3.small"
react_app_min_size         = 1
react_app_max_size         = 2
react_app_desired_capacity = 1

# ─── Trading App (smaller instances) ──────────────────
trading_app_instance_type    = "t3.medium"
trading_app_min_size         = 1
trading_app_max_size         = 2
trading_app_desired_capacity = 1

# ─── EKS (minimal for dev) ────────────────────────────
enable_eks              = true
eks_cluster_version     = "1.28"
eks_node_instance_types = ["t3.medium"]
eks_node_min_size       = 1
eks_node_max_size       = 3
eks_node_desired_size   = 2

# ─── RDS (smaller, no Multi-AZ) ──────────────────────
rds_instance_class          = "db.t3.medium"
rds_allocated_storage       = 20
rds_max_allocated_storage   = 100
rds_multi_az                = false
rds_backup_retention_period = 7
rds_deletion_protection     = false

# ─── Security (relaxed for dev) ───────────────────────
enable_waf       = false
enable_guardduty = false
enable_config    = false

# ─── Monitoring ───────────────────────────────────────
enable_enhanced_monitoring    = false
cloudwatch_log_retention_days = 14

# ─── Tags ─────────────────────────────────────────────
team        = "platform-engineering"
cost_center = "engineering-dev"
extra_tags = {
  AutoShutdown = "true"
  CostSaving   = "true"
}
