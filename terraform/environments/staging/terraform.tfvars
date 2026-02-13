########################################
# Staging Environment Configuration
# Production-like but moderate sizing
########################################

environment    = "staging"
aws_region     = "ap-northeast-1"
aws_account_id = "222222222222" # Replace with actual staging account ID

# ─── Networking ─────────────────────────────────────────
vpc_cidr              = "10.20.0.0/16"
availability_zones    = ["ap-northeast-1a", "ap-northeast-1c", "ap-northeast-1d"]
public_subnet_cidrs   = ["10.20.1.0/24", "10.20.2.0/24", "10.20.3.0/24"]
private_subnet_cidrs  = ["10.20.11.0/24", "10.20.12.0/24", "10.20.13.0/24"]
database_subnet_cidrs = ["10.20.21.0/24", "10.20.22.0/24", "10.20.23.0/24"]

# ─── React App ─────────────────────────────────────────
react_app_instance_type    = "t3.medium"
react_app_min_size         = 2
react_app_max_size         = 4
react_app_desired_capacity = 2

# ─── Trading App ──────────────────────────────────────
trading_app_instance_type    = "c5.large"
trading_app_min_size         = 2
trading_app_max_size         = 4
trading_app_desired_capacity = 2

# ─── EKS ──────────────────────────────────────────────
enable_eks              = true
eks_cluster_version     = "1.28"
eks_node_instance_types = ["m5.large"]
eks_node_min_size       = 2
eks_node_max_size       = 6
eks_node_desired_size   = 3

# ─── RDS ──────────────────────────────────────────────
rds_instance_class          = "db.r6g.large"
rds_allocated_storage       = 50
rds_max_allocated_storage   = 200
rds_multi_az                = true
rds_backup_retention_period = 14
rds_deletion_protection     = true

# ─── Security ─────────────────────────────────────────
enable_waf       = true
enable_guardduty = true
enable_config    = true

# ─── Monitoring ───────────────────────────────────────
enable_enhanced_monitoring    = true
cloudwatch_log_retention_days = 30

# ─── Tags ─────────────────────────────────────────────
team        = "platform-engineering"
cost_center = "engineering-staging"
