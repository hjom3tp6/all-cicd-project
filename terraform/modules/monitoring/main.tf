########################################
# Monitoring Module
# CloudWatch Alarms, Dashboards, SNS
########################################

variable "project_name" { type = string }
variable "environment" { type = string }
variable "aws_region" { type = string }
variable "alarm_sns_topic_arn" {
  type    = string
  default = ""
}
variable "alb_arn_suffix" { type = string }
variable "rds_instance_id" { type = string }
variable "react_asg_name" { type = string }
variable "trading_asg_name" { type = string }
variable "eks_cluster_name" {
  type    = string
  default = ""
}
variable "cpu_alarm_threshold" {
  type    = number
  default = 70
}
variable "memory_alarm_threshold" {
  type    = number
  default = 75
}
variable "rds_connection_threshold" {
  type    = number
  default = 100
}
variable "tags" {
  type    = map(string)
  default = {}
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
  has_sns     = var.alarm_sns_topic_arn != ""
}

# ─── SNS Topic (if not provided) ──────────────────────
resource "aws_sns_topic" "alarms" {
  count = local.has_sns ? 0 : 1
  name  = "${local.name_prefix}-alarms"

  kms_master_key_id = "alias/aws/sns"

  tags = var.tags
}

locals {
  sns_topic_arn = local.has_sns ? var.alarm_sns_topic_arn : aws_sns_topic.alarms[0].arn
}

# ─── ALB Alarms ────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "alb_5xx" {
  alarm_name          = "${local.name_prefix}-alb-5xx-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "HTTPCode_ELB_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = 300
  statistic           = "Sum"
  threshold           = 50
  alarm_description   = "ALB 5XX errors exceed threshold"
  alarm_actions       = [local.sns_topic_arn]
  ok_actions          = [local.sns_topic_arn]
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
  }

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "alb_target_response_time" {
  alarm_name          = "${local.name_prefix}-alb-response-time"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "TargetResponseTime"
  namespace           = "AWS/ApplicationELB"
  period              = 300
  statistic           = "Average"
  threshold           = 2.0
  alarm_description   = "ALB target response time exceeds 2 seconds"
  alarm_actions       = [local.sns_topic_arn]
  treat_missing_data  = "notBreaching"

  dimensions = {
    LoadBalancer = var.alb_arn_suffix
  }

  tags = var.tags
}

# ─── RDS Alarms ────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${local.name_prefix}-rds-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = var.cpu_alarm_threshold
  alarm_description   = "RDS CPU utilization exceeds threshold"
  alarm_actions       = [local.sns_topic_arn]
  ok_actions          = [local.sns_topic_arn]

  dimensions = {
    DBInstanceIdentifier = var.rds_instance_id
  }

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "rds_connections" {
  alarm_name          = "${local.name_prefix}-rds-connections"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "DatabaseConnections"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = var.rds_connection_threshold
  alarm_description   = "RDS connection count exceeds threshold"
  alarm_actions       = [local.sns_topic_arn]

  dimensions = {
    DBInstanceIdentifier = var.rds_instance_id
  }

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "rds_free_storage" {
  alarm_name          = "${local.name_prefix}-rds-free-storage"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  metric_name         = "FreeStorageSpace"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 10737418240 # 10 GB in bytes
  alarm_description   = "RDS free storage space is below 10 GB"
  alarm_actions       = [local.sns_topic_arn]

  dimensions = {
    DBInstanceIdentifier = var.rds_instance_id
  }

  tags = var.tags
}

# ─── ASG Alarms ────────────────────────────────────────
resource "aws_cloudwatch_metric_alarm" "react_cpu" {
  alarm_name          = "${local.name_prefix}-react-asg-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = var.cpu_alarm_threshold
  alarm_description   = "React App ASG CPU utilization exceeds threshold"
  alarm_actions       = [local.sns_topic_arn]

  dimensions = {
    AutoScalingGroupName = var.react_asg_name
  }

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "trading_cpu" {
  alarm_name          = "${local.name_prefix}-trading-asg-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = var.cpu_alarm_threshold
  alarm_description   = "Trading System ASG CPU utilization exceeds threshold"
  alarm_actions       = [local.sns_topic_arn]

  dimensions = {
    AutoScalingGroupName = var.trading_asg_name
  }

  tags = var.tags
}

# ─── CloudWatch Dashboard ─────────────────────────────
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${local.name_prefix}-overview"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title   = "ALB Request Count"
          metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix, { stat = "Sum" }]]
          period  = 300
          region  = var.aws_region
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title = "ALB Response Time"
          metrics = [
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "Average" }],
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p99" }]
          ]
          period = 300
          region = var.aws_region
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          title = "RDS CPU & Connections"
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", var.rds_instance_id],
            ["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", var.rds_instance_id]
          ]
          period = 300
          region = var.aws_region
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          title = "ASG CPU Utilization"
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.react_asg_name],
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.trading_asg_name]
          ]
          period = 300
          region = var.aws_region
        }
      }
    ]
  })
}

# ─── Outputs ───────────────────────────────────────────
output "sns_topic_arn" { value = local.sns_topic_arn }
output "dashboard_name" { value = aws_cloudwatch_dashboard.main.dashboard_name }
