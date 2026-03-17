########################################
# RDS MySQL Module
# Enterprise-Grade Database with Encryption
########################################

variable "project_name" { type = string }
variable "environment" { type = string }
variable "vpc_id" { type = string }
variable "database_subnet_ids" { type = list(string) }
variable "instance_class" { type = string }
variable "engine_version" { type = string }
variable "allocated_storage" { type = number }
variable "max_allocated_storage" { type = number }
variable "multi_az" { type = bool }
variable "backup_retention_period" { type = number }
variable "deletion_protection" { type = bool }
variable "database_name" { type = string }
variable "security_group_ids" { type = list(string) }
variable "kms_key_arn" { type = string }
variable "enable_enhanced_monitoring" {
  type    = bool
  default = true
}
variable "monitoring_role_arn" { type = string }
variable "cloudwatch_log_retention" {
  type    = number
  default = 90
}
variable "enable_performance_insights" {
  type    = bool
  default = true
}
variable "performance_insights_kms_key_arn" {
  type    = string
  default = ""
}
variable "tags" {
  type    = map(string)
  default = {}
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# ─── DB Subnet Group ──────────────────────────────────
resource "aws_db_subnet_group" "main" {
  name       = "${local.name_prefix}-rds-subnet-group"
  subnet_ids = var.database_subnet_ids

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-rds-subnet-group"
  })
}

# ─── RDS Parameter Group ──────────────────────────────
resource "aws_db_parameter_group" "main" {
  name_prefix = "${local.name_prefix}-mysql-"
  family      = "mysql8.0"
  description = "Custom parameter group for ${local.name_prefix}"

  # Security & Performance Parameters
  parameter {
    name  = "require_secure_transport"
    value = "1" # Force SSL connections
  }

  parameter {
    name  = "log_bin_trust_function_creators"
    value = "0"
  }

  parameter {
    name  = "general_log"
    value = "0" # Disable in production for performance
  }

  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  parameter {
    name  = "long_query_time"
    value = "2"
  }

  parameter {
    name  = "log_output"
    value = "FILE"
  }

  # Performance tuning
  parameter {
    name  = "innodb_buffer_pool_size"
    value = "{DBInstanceClassMemory*3/4}"
  }

  parameter {
    name  = "max_connections"
    value = "500"
  }

  parameter {
    name         = "character_set_server"
    value        = "utf8mb4"
    apply_method = "pending-reboot"
  }

  parameter {
    name         = "collation_server"
    value        = "utf8mb4_unicode_ci"
    apply_method = "pending-reboot"
  }

  lifecycle {
    create_before_destroy = true
  }

  tags = var.tags
}

# ─── Secrets Manager for RDS Credentials ──────────────
resource "random_password" "rds_master" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "aws_secretsmanager_secret" "rds_credentials" {
  name        = "${local.name_prefix}/rds/master-credentials"
  description = "RDS MySQL master credentials for ${local.name_prefix}"
  kms_key_id  = var.kms_key_arn

  # Allow recovery within 30 days
  recovery_window_in_days = 30

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-rds-credentials"
  })
}

resource "aws_secretsmanager_secret_version" "rds_credentials" {
  secret_id = aws_secretsmanager_secret.rds_credentials.id
  secret_string = jsonencode({
    username = "admin_${var.environment}"
    password = random_password.rds_master.result
    engine   = "mysql"
    host     = aws_db_instance.main.address
    port     = aws_db_instance.main.port
    dbname   = var.database_name
  })
}

# ─── RDS Instance ─────────────────────────────────────
resource "aws_db_instance" "main" {
  identifier = "${local.name_prefix}-mysql"

  engine         = "mysql"
  engine_version = var.engine_version
  instance_class = var.instance_class

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = var.kms_key_arn

  db_name  = var.database_name
  username = "admin_${var.environment}"
  password = random_password.rds_master.result

  multi_az               = var.multi_az
  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = var.security_group_ids
  parameter_group_name   = aws_db_parameter_group.main.name

  # Backup Configuration
  backup_retention_period = var.backup_retention_period
  backup_window           = "03:00-04:00" # UTC
  maintenance_window      = "sun:04:00-sun:05:00"
  copy_tags_to_snapshot   = true

  # Monitoring
  monitoring_interval                   = var.enable_enhanced_monitoring ? 60 : 0
  monitoring_role_arn                   = var.enable_enhanced_monitoring ? var.monitoring_role_arn : null
  performance_insights_enabled          = var.enable_performance_insights
  performance_insights_kms_key_id       = var.enable_performance_insights ? var.performance_insights_kms_key_arn : null
  performance_insights_retention_period = var.enable_performance_insights ? 731 : null # 2 years

  # CloudWatch Logs Export
  enabled_cloudwatch_logs_exports = ["audit", "error", "general", "slowquery"]

  # Security
  deletion_protection                 = var.deletion_protection
  skip_final_snapshot                 = var.environment == "dev"
  final_snapshot_identifier           = var.environment != "dev" ? "${local.name_prefix}-final-snapshot" : null
  publicly_accessible                 = false
  iam_database_authentication_enabled = true
  auto_minor_version_upgrade          = true

  # Apply changes during maintenance window in production
  apply_immediately = var.environment != "production"

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-mysql"
  })

  lifecycle {
    prevent_destroy = false # Set to true in real production
  }
}

# ─── Read Replica (Production Only) ───────────────────
resource "aws_db_instance" "read_replica" {
  count = var.environment == "production" ? 1 : 0

  identifier          = "${local.name_prefix}-mysql-replica"
  replicate_source_db = aws_db_instance.main.identifier
  instance_class      = var.instance_class

  storage_encrypted = true
  kms_key_id        = var.kms_key_arn

  vpc_security_group_ids = var.security_group_ids
  parameter_group_name   = aws_db_parameter_group.main.name

  monitoring_interval          = var.enable_enhanced_monitoring ? 60 : 0
  monitoring_role_arn          = var.enable_enhanced_monitoring ? var.monitoring_role_arn : null
  performance_insights_enabled = var.enable_performance_insights

  publicly_accessible        = false
  auto_minor_version_upgrade = true
  apply_immediately          = false

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-mysql-replica"
  })
}

# ─── CloudWatch Log Groups ────────────────────────────
resource "aws_cloudwatch_log_group" "rds_audit" {
  name              = "/aws/rds/instance/${local.name_prefix}-mysql/audit"
  retention_in_days = var.cloudwatch_log_retention

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "rds_error" {
  name              = "/aws/rds/instance/${local.name_prefix}-mysql/error"
  retention_in_days = var.cloudwatch_log_retention

  tags = var.tags
}

resource "aws_cloudwatch_log_group" "rds_slowquery" {
  name              = "/aws/rds/instance/${local.name_prefix}-mysql/slowquery"
  retention_in_days = var.cloudwatch_log_retention

  tags = var.tags
}

# ─── Outputs ───────────────────────────────────────────
output "endpoint" { value = aws_db_instance.main.endpoint }
output "address" { value = aws_db_instance.main.address }
output "port" { value = aws_db_instance.main.port }
output "instance_id" { value = aws_db_instance.main.identifier }
output "database_name" { value = aws_db_instance.main.db_name }
output "secret_arn" { value = aws_secretsmanager_secret.rds_credentials.arn }
output "read_replica_endpoints" {
  value = var.environment == "production" ? [aws_db_instance.read_replica[0].endpoint] : []
}
