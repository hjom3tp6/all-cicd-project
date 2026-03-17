########################################
# EC2 Auto Scaling Group Module
# Blue-Green Deployment Ready
########################################

variable "project_name" { type = string }
variable "environment" { type = string }
variable "app_name" { type = string }
variable "vpc_id" { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "instance_type" { type = string }
variable "ami_id" { type = string }
variable "min_size" { type = number }
variable "max_size" { type = number }
variable "desired_capacity" { type = number }
variable "security_group_ids" { type = list(string) }
variable "iam_instance_profile" { type = string }
variable "target_group_arns" { type = list(string) }
variable "kms_key_arn" { type = string }
variable "deployment_color" {
  type    = string
  default = "blue"
}
variable "health_check_type" {
  type    = string
  default = "ELB"
}
variable "health_check_grace_period" {
  type    = number
  default = 300
}
variable "tags" {
  type    = map(string)
  default = {}
}

locals {
  name_prefix = "${var.project_name}-${var.environment}-${var.app_name}"
}

# ─── Launch Template ──────────────────────────────────
resource "aws_launch_template" "main" {
  name_prefix   = "${local.name_prefix}-"
  image_id      = var.ami_id
  instance_type = var.instance_type

  iam_instance_profile {
    name = var.iam_instance_profile
  }

  vpc_security_group_ids = var.security_group_ids

  # EBS Encryption (Enterprise Requirement)
  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 50
      volume_type           = "gp3"
      iops                  = 3000
      throughput            = 125
      encrypted             = true
      kms_key_id            = var.kms_key_arn
      delete_on_termination = true
    }
  }

  # IMDSv2 Required (Security Best Practice)
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # Enforce IMDSv2
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  # Enable detailed monitoring
  monitoring {
    enabled = true
  }

  # User data for CloudWatch Agent & app startup
  user_data = base64encode(templatefile("${path.module}/templates/userdata.sh.tpl", {
    app_name    = var.app_name
    environment = var.environment
    region      = data.aws_region.current.name
  }))

  tag_specifications {
    resource_type = "instance"
    tags = merge(var.tags, {
      Name            = "${local.name_prefix}-${var.deployment_color}"
      DeploymentColor = var.deployment_color
      Application     = var.app_name
    })
  }

  tag_specifications {
    resource_type = "volume"
    tags = merge(var.tags, {
      Name = "${local.name_prefix}-volume"
    })
  }

  lifecycle {
    create_before_destroy = true
  }

  tags = var.tags
}

data "aws_region" "current" {}

# ─── Auto Scaling Group ───────────────────────────────
resource "aws_autoscaling_group" "main" {
  name                = "${local.name_prefix}-${var.deployment_color}"
  vpc_zone_identifier = var.private_subnet_ids
  target_group_arns   = var.target_group_arns
  min_size            = var.min_size
  max_size            = var.max_size
  desired_capacity    = var.desired_capacity

  health_check_type         = var.health_check_type
  health_check_grace_period = var.health_check_grace_period

  launch_template {
    id      = aws_launch_template.main.id
    version = "$Latest"
  }

  # Instance refresh for rolling updates
  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 50
      instance_warmup        = var.health_check_grace_period
    }
  }

  # Termination policies
  termination_policies = ["OldestLaunchTemplate", "OldestInstance"]

  # Protect from scale-in during deployment
  protect_from_scale_in = false

  # Warm pool for faster blue-green switches (Production)
  dynamic "warm_pool" {
    for_each = var.environment == "production" ? [1] : []
    content {
      pool_state                  = "Stopped"
      min_size                    = var.min_size
      max_group_prepared_capacity = var.max_size
    }
  }

  tag {
    key                 = "Name"
    value               = "${local.name_prefix}-${var.deployment_color}"
    propagate_at_launch = true
  }

  tag {
    key                 = "DeploymentColor"
    value               = var.deployment_color
    propagate_at_launch = true
  }

  tag {
    key                 = "Environment"
    value               = var.environment
    propagate_at_launch = true
  }

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [desired_capacity] # Managed by scaling policies
  }
}

# ─── Scaling Policies ─────────────────────────────────
resource "aws_autoscaling_policy" "cpu_target_tracking" {
  name                   = "${local.name_prefix}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.main.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.environment == "production" ? 60.0 : 70.0
  }
}

resource "aws_autoscaling_policy" "request_count_target" {
  name                   = "${local.name_prefix}-request-target"
  autoscaling_group_name = aws_autoscaling_group.main.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = var.target_group_arns[0] # Blue TG
    }
    target_value = 1000.0
  }
}

# ─── Outputs ───────────────────────────────────────────
output "asg_name" { value = aws_autoscaling_group.main.name }
output "asg_arn" { value = aws_autoscaling_group.main.arn }
output "launch_template_id" { value = aws_launch_template.main.id }
output "launch_template_latest_version" { value = aws_launch_template.main.latest_version }
