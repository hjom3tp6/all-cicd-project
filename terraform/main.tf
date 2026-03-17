########################################
# Root Main - Module Composition
# Enterprise Infrastructure Orchestration
########################################

# ─── Networking ─────────────────────────────────────────
module "vpc" {
  source = "./modules/vpc"

  project_name          = var.project_name
  environment           = var.environment
  vpc_cidr              = var.vpc_cidr
  availability_zones    = var.availability_zones
  public_subnet_cidrs   = var.public_subnet_cidrs
  private_subnet_cidrs  = var.private_subnet_cidrs
  database_subnet_cidrs = var.database_subnet_cidrs

  enable_nat_gateway = true
  single_nat_gateway = var.environment == "dev" ? true : false # Cost optimization for dev
  enable_vpn_gateway = local.is_production
  enable_flow_logs   = true
  flow_log_retention = var.cloudwatch_log_retention_days

  tags = local.common_tags
}

# ─── Security (KMS, IAM, Security Groups) ──────────────
module "security" {
  source = "./modules/security"

  project_name        = var.project_name
  environment         = var.environment
  vpc_id              = module.vpc.vpc_id
  vpc_cidr            = var.vpc_cidr
  aws_account_id      = var.aws_account_id
  aws_region          = var.aws_region
  enable_guardduty    = var.enable_guardduty
  enable_config       = var.enable_config
  allowed_cidr_blocks = var.allowed_cidr_blocks

  tags = local.common_tags
}

# ─── ALB (Application Load Balancer for Blue-Green) ────
module "alb" {
  source = "./modules/alb"

  project_name          = var.project_name
  environment           = var.environment
  vpc_id                = module.vpc.vpc_id
  public_subnet_ids     = module.vpc.public_subnet_ids
  ssl_certificate_arn   = var.ssl_certificate_arn
  alb_security_group_id = module.security.alb_security_group_id
  enable_waf            = var.enable_waf

  # Blue-Green target group configuration
  react_app_config = {
    health_check_path = "/health"
    port              = 80
  }

  trading_app_config = {
    health_check_path = "/actuator/health"
    port              = 8080
  }

  tags = local.common_tags
}

# ─── React App (EC2 + Nginx, Blue-Green ASG) ──────────
module "react_app" {
  source = "./modules/ec2-asg"

  project_name         = var.project_name
  environment          = var.environment
  app_name             = "react-frontend"
  vpc_id               = module.vpc.vpc_id
  private_subnet_ids   = module.vpc.private_subnet_ids
  instance_type        = var.react_app_instance_type
  ami_id               = var.react_app_ami_id
  min_size             = var.react_app_min_size
  max_size             = var.react_app_max_size
  desired_capacity     = var.react_app_desired_capacity
  security_group_ids   = [module.security.react_app_security_group_id]
  iam_instance_profile = module.security.ec2_instance_profile_name
  target_group_arns    = module.alb.react_app_target_group_arns
  kms_key_arn          = module.security.ebs_kms_key_arn

  # Blue-Green deployment
  deployment_color = local.active_color

  # Health check
  health_check_type         = "ELB"
  health_check_grace_period = 300

  tags = local.common_tags
}

# ─── Trading App (Spring Boot EC2, Blue-Green ASG) ────
module "trading_app" {
  source = "./modules/ec2-asg"

  project_name         = var.project_name
  environment          = var.environment
  app_name             = "trading-system"
  vpc_id               = module.vpc.vpc_id
  private_subnet_ids   = module.vpc.private_subnet_ids
  instance_type        = var.trading_app_instance_type
  ami_id               = var.trading_app_ami_id
  min_size             = var.trading_app_min_size
  max_size             = var.trading_app_max_size
  desired_capacity     = var.trading_app_desired_capacity
  security_group_ids   = [module.security.trading_app_security_group_id]
  iam_instance_profile = module.security.ec2_instance_profile_name
  target_group_arns    = module.alb.trading_app_target_group_arns
  kms_key_arn          = module.security.ebs_kms_key_arn

  # Blue-Green deployment
  deployment_color = local.active_color

  # Health check
  health_check_type         = "ELB"
  health_check_grace_period = 600 # Trading system needs more warm-up time

  tags = local.common_tags
}

# ─── EKS Cluster (Python Notification Service) ────────
module "eks" {
  source = "./modules/eks"
  count  = var.enable_eks ? 1 : 0

  project_name              = var.project_name
  environment               = var.environment
  cluster_version           = var.eks_cluster_version
  vpc_id                    = module.vpc.vpc_id
  private_subnet_ids        = module.vpc.private_subnet_ids
  node_instance_types       = var.eks_node_instance_types
  node_min_size             = var.eks_node_min_size
  node_max_size             = var.eks_node_max_size
  node_desired_size         = var.eks_node_desired_size
  cluster_security_group_id = module.security.eks_cluster_security_group_id
  node_security_group_id    = module.security.eks_node_security_group_id
  kms_key_arn               = module.security.eks_kms_key_arn

  # EKS Add-ons
  enable_cluster_autoscaler = true
  enable_metrics_server     = true
  enable_aws_lb_controller  = true
  enable_external_dns       = local.is_production || local.is_staging
  enable_fluentbit          = true

  tags = local.common_tags
}

# ─── RDS MySQL ─────────────────────────────────────────
module "rds" {
  source = "./modules/rds"

  project_name               = var.project_name
  environment                = var.environment
  vpc_id                     = module.vpc.vpc_id
  database_subnet_ids        = module.vpc.database_subnet_ids
  instance_class             = var.rds_instance_class
  engine_version             = var.rds_engine_version
  allocated_storage          = var.rds_allocated_storage
  max_allocated_storage      = var.rds_max_allocated_storage
  multi_az                   = var.rds_multi_az
  backup_retention_period    = var.rds_backup_retention_period
  deletion_protection        = var.rds_deletion_protection
  database_name              = var.rds_database_name
  security_group_ids         = [module.security.rds_security_group_id]
  kms_key_arn                = module.security.rds_kms_key_arn
  enable_enhanced_monitoring = var.enable_enhanced_monitoring
  monitoring_role_arn        = module.security.rds_monitoring_role_arn
  cloudwatch_log_retention   = var.cloudwatch_log_retention_days

  # Performance Insights (Enterprise)
  enable_performance_insights      = true
  performance_insights_kms_key_arn = module.security.rds_kms_key_arn

  tags = local.common_tags
}

# ─── Monitoring & Alerting ─────────────────────────────
module "monitoring" {
  source = "./modules/monitoring"

  project_name        = var.project_name
  environment         = var.environment
  aws_region          = var.aws_region
  alarm_sns_topic_arn = var.alarm_sns_topic_arn

  # Resources to monitor
  alb_arn_suffix   = module.alb.alb_arn_suffix
  rds_instance_id  = module.rds.instance_id
  react_asg_name   = module.react_app.asg_name
  trading_asg_name = module.trading_app.asg_name
  eks_cluster_name = var.enable_eks ? module.eks[0].cluster_name : ""

  # Thresholds
  cpu_alarm_threshold      = local.is_production ? 70 : 80
  memory_alarm_threshold   = local.is_production ? 75 : 85
  rds_connection_threshold = local.is_production ? 100 : 50

  tags = local.common_tags
}
