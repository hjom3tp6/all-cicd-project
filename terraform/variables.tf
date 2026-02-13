########################################
# Root Variables Definition
# Enterprise Multi-Environment Configuration
########################################

# ─── General ────────────────────────────────────────────
variable "project_name" {
  description = "Project name used for resource naming and tagging"
  type        = string
  default     = "enterprise-cicd"
}

variable "environment" {
  description = "Environment name (dev/staging/production)"
  type        = string
  validation {
    condition     = contains(["dev", "staging", "production"], var.environment)
    error_message = "Environment must be one of: dev, staging, production."
  }
}

variable "aws_region" {
  description = "Primary AWS region"
  type        = string
  default     = "ap-northeast-1"
}

variable "dr_region" {
  description = "Disaster recovery AWS region"
  type        = string
  default     = "ap-southeast-1"
}

variable "aws_account_id" {
  description = "AWS Account ID for the target environment"
  type        = string
}

# ─── Networking ─────────────────────────────────────────
variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "List of availability zones to use"
  type        = list(string)
  default     = ["ap-northeast-1a", "ap-northeast-1c", "ap-northeast-1d"]
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets (application tier)"
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24", "10.0.13.0/24"]
}

variable "database_subnet_cidrs" {
  description = "CIDR blocks for database subnets (isolated)"
  type        = list(string)
  default     = ["10.0.21.0/24", "10.0.22.0/24", "10.0.23.0/24"]
}

# ─── EC2 / React App (Blue-Green) ──────────────────────
variable "react_app_instance_type" {
  description = "EC2 instance type for React app"
  type        = string
  default     = "t3.medium"
}

variable "react_app_ami_id" {
  description = "AMI ID for React app EC2 instances (built by Packer/Ansible)"
  type        = string
  default     = ""
}

variable "react_app_min_size" {
  description = "Minimum number of React app instances in ASG"
  type        = number
  default     = 2
}

variable "react_app_max_size" {
  description = "Maximum number of React app instances in ASG"
  type        = number
  default     = 6
}

variable "react_app_desired_capacity" {
  description = "Desired number of React app instances"
  type        = number
  default     = 2
}

# ─── EC2 / Spring Boot Trading System (Blue-Green) ─────
variable "trading_app_instance_type" {
  description = "EC2 instance type for Trading system"
  type        = string
  default     = "c5.xlarge"
}

variable "trading_app_ami_id" {
  description = "AMI ID for Trading system EC2 instances"
  type        = string
  default     = ""
}

variable "trading_app_min_size" {
  description = "Minimum number of Trading app instances in ASG"
  type        = number
  default     = 2
}

variable "trading_app_max_size" {
  description = "Maximum number of Trading app instances in ASG"
  type        = number
  default     = 8
}

variable "trading_app_desired_capacity" {
  description = "Desired number of Trading app instances"
  type        = number
  default     = 3
}

# ─── EKS / Python Notification Service ─────────────────
variable "eks_cluster_version" {
  description = "Kubernetes version for EKS cluster"
  type        = string
  default     = "1.28"
}

variable "eks_node_instance_types" {
  description = "Instance types for EKS managed node groups"
  type        = list(string)
  default     = ["m5.large", "m5.xlarge"]
}

variable "eks_node_min_size" {
  description = "Minimum number of EKS nodes"
  type        = number
  default     = 2
}

variable "eks_node_max_size" {
  description = "Maximum number of EKS nodes"
  type        = number
  default     = 10
}

variable "eks_node_desired_size" {
  description = "Desired number of EKS nodes"
  type        = number
  default     = 3
}

variable "enable_eks" {
  description = "Whether to create EKS cluster (can disable for dev to save cost)"
  type        = bool
  default     = true
}

# ─── RDS MySQL ──────────────────────────────────────────
variable "rds_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.r6g.large"
}

variable "rds_engine_version" {
  description = "MySQL engine version"
  type        = string
  default     = "8.0.35"
}

variable "rds_allocated_storage" {
  description = "Allocated storage in GB"
  type        = number
  default     = 100
}

variable "rds_max_allocated_storage" {
  description = "Maximum allocated storage for autoscaling in GB"
  type        = number
  default     = 500
}

variable "rds_multi_az" {
  description = "Enable Multi-AZ deployment"
  type        = bool
  default     = true
}

variable "rds_backup_retention_period" {
  description = "Number of days to retain automated backups"
  type        = number
  default     = 14
}

variable "rds_deletion_protection" {
  description = "Enable deletion protection"
  type        = bool
  default     = true
}

variable "rds_database_name" {
  description = "Default database name"
  type        = string
  default     = "enterprise_db"
}

# ─── Security & Encryption ─────────────────────────────
variable "enable_waf" {
  description = "Enable WAF for ALB"
  type        = bool
  default     = true
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to access the VPN/Bastion"
  type        = list(string)
  default     = []
}

variable "ssl_certificate_arn" {
  description = "ARN of ACM SSL certificate for HTTPS"
  type        = string
  default     = ""
}

variable "enable_guardduty" {
  description = "Enable Amazon GuardDuty for threat detection"
  type        = bool
  default     = true
}

variable "enable_config" {
  description = "Enable AWS Config for compliance monitoring"
  type        = bool
  default     = true
}

# ─── Monitoring & Logging ──────────────────────────────
variable "enable_enhanced_monitoring" {
  description = "Enable enhanced monitoring for RDS"
  type        = bool
  default     = true
}

variable "cloudwatch_log_retention_days" {
  description = "CloudWatch log retention period in days"
  type        = number
  default     = 90
}

variable "alarm_sns_topic_arn" {
  description = "SNS topic ARN for CloudWatch alarms"
  type        = string
  default     = ""
}

# ─── Tags ───────────────────────────────────────────────
variable "team" {
  description = "Team name for resource tagging"
  type        = string
  default     = "platform-engineering"
}

variable "cost_center" {
  description = "Cost center for billing"
  type        = string
  default     = "engineering"
}

variable "extra_tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
