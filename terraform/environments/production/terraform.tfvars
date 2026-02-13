########################################
# Production Environment Configuration
# Full enterprise-grade, all security on
########################################

environment    = "production"
aws_region     = "ap-northeast-1"
dr_region      = "ap-southeast-1"
aws_account_id = "333333333333" # Replace with actual production account ID

# ─── Networking ─────────────────────────────────────────
vpc_cidr              = "10.30.0.0/16"
availability_zones    = ["ap-northeast-1a", "ap-northeast-1c", "ap-northeast-1d"]
public_subnet_cidrs   = ["10.30.1.0/24", "10.30.2.0/24", "10.30.3.0/24"]
private_subnet_cidrs  = ["10.30.11.0/24", "10.30.12.0/24", "10.30.13.0/24"]
database_subnet_cidrs = ["10.30.21.0/24", "10.30.22.0/24", "10.30.23.0/24"]

# ─── React App (production sizing) ────────────────────
react_app_instance_type    = "c5.xlarge"
react_app_min_size         = 3
react_app_max_size         = 12
react_app_desired_capacity = 4

# ─── Trading App (high-performance) ──────────────────
trading_app_instance_type    = "c5.2xlarge"
trading_app_min_size         = 3
trading_app_max_size         = 16
trading_app_desired_capacity = 6

# ─── EKS ──────────────────────────────────────────────
enable_eks              = true
eks_cluster_version     = "1.28"
eks_node_instance_types = ["m5.xlarge", "m5.2xlarge"]
eks_node_min_size       = 3
eks_node_max_size       = 20
eks_node_desired_size   = 6

# ─── RDS (production-grade) ──────────────────────────
rds_instance_class          = "db.r6g.2xlarge"
rds_engine_version          = "8.0.35"
rds_allocated_storage       = 200
rds_max_allocated_storage   = 1000
rds_multi_az                = true
rds_backup_retention_period = 35  # Max retention
rds_deletion_protection     = true

# ─── Security (all features enabled) ─────────────────
enable_waf          = true
enable_guardduty    = true
enable_config       = true
ssl_certificate_arn = "" # Replace with actual ACM certificate ARN

# ─── Monitoring ───────────────────────────────────────
enable_enhanced_monitoring    = true
cloudwatch_log_retention_days = 365 # 1 year retention for compliance
alarm_sns_topic_arn           = ""  # Replace with PagerDuty/OpsGenie SNS topic

# ─── Tags ─────────────────────────────────────────────
team        = "platform-engineering"
cost_center = "engineering-production"
extra_tags = {
  Compliance    = "SOC2"
  DataClass     = "confidential"
  BackupPolicy  = "daily"
}
