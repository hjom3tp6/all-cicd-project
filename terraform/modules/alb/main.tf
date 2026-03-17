########################################
# ALB Module
# Blue-Green Deployment with Dual Target Groups
########################################

variable "project_name" { type = string }
variable "environment" { type = string }
variable "vpc_id" { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "ssl_certificate_arn" {
  type    = string
  default = ""
}
variable "alb_security_group_id" { type = string }
variable "enable_waf" {
  type    = bool
  default = true
}
variable "react_app_config" {
  type = object({
    health_check_path = string
    port              = number
  })
}
variable "trading_app_config" {
  type = object({
    health_check_path = string
    port              = number
  })
}
variable "tags" {
  type    = map(string)
  default = {}
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# ─── Application Load Balancer ─────────────────────────
resource "aws_lb" "main" {
  name               = "${local.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [var.alb_security_group_id]
  subnets            = var.public_subnet_ids

  enable_deletion_protection = var.environment == "production"
  enable_http2               = true
  drop_invalid_header_fields = true # Security: prevent HTTP request smuggling

  access_logs {
    bucket  = aws_s3_bucket.alb_logs.id
    prefix  = "alb-logs"
    enabled = true
  }

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-alb"
  })
}

# ─── S3 Bucket for ALB Access Logs ─────────────────────
resource "aws_s3_bucket" "alb_logs" {
  bucket = "${local.name_prefix}-alb-access-logs"

  tags = merge(var.tags, {
    Name = "${local.name_prefix}-alb-access-logs"
  })
}

resource "aws_s3_bucket_versioning" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id

  rule {
    id     = "expire-old-logs"
    status = "Enabled"

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }

    transition {
      days          = 90
      storage_class = "GLACIER"
    }

    expiration {
      days = 365
    }
  }
}

# ─── HTTPS Listener ───────────────────────────────────
resource "aws_lb_listener" "https" {
  count = var.ssl_certificate_arn != "" ? 1 : 0

  load_balancer_arn = aws_lb.main.arn
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06" # TLS 1.3
  certificate_arn   = var.ssl_certificate_arn

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "Not Found"
      status_code  = "404"
    }
  }

  tags = var.tags
}

# HTTP → HTTPS Redirect
resource "aws_lb_listener" "http_redirect" {
  load_balancer_arn = aws_lb.main.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }

  tags = var.tags
}

# ─── React App Target Groups (Blue/Green) ─────────────
resource "aws_lb_target_group" "react_blue" {
  name     = "${local.name_prefix}-react-blue"
  port     = var.react_app_config.port
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    enabled             = true
    healthy_threshold   = 3
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    path                = var.react_app_config.health_check_path
    matcher             = "200"
  }

  deregistration_delay = 30

  stickiness {
    type            = "lb_cookie"
    cookie_duration = 86400
    enabled         = false
  }

  tags = merge(var.tags, {
    Name            = "${local.name_prefix}-react-blue"
    DeploymentColor = "blue"
  })
}

resource "aws_lb_target_group" "react_green" {
  name     = "${local.name_prefix}-react-green"
  port     = var.react_app_config.port
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    enabled             = true
    healthy_threshold   = 3
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    path                = var.react_app_config.health_check_path
    matcher             = "200"
  }

  deregistration_delay = 30

  tags = merge(var.tags, {
    Name            = "${local.name_prefix}-react-green"
    DeploymentColor = "green"
  })
}

# ─── Trading App Target Groups (Blue/Green) ───────────
resource "aws_lb_target_group" "trading_blue" {
  name     = "${local.name_prefix}-trading-blue"
  port     = var.trading_app_config.port
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    enabled             = true
    healthy_threshold   = 3
    unhealthy_threshold = 5
    timeout             = 10
    interval            = 30
    path                = var.trading_app_config.health_check_path
    matcher             = "200"
  }

  deregistration_delay = 60 # Longer drain for trading system

  tags = merge(var.tags, {
    Name            = "${local.name_prefix}-trading-blue"
    DeploymentColor = "blue"
  })
}

resource "aws_lb_target_group" "trading_green" {
  name     = "${local.name_prefix}-trading-green"
  port     = var.trading_app_config.port
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    enabled             = true
    healthy_threshold   = 3
    unhealthy_threshold = 5
    timeout             = 10
    interval            = 30
    path                = var.trading_app_config.health_check_path
    matcher             = "200"
  }

  deregistration_delay = 60

  tags = merge(var.tags, {
    Name            = "${local.name_prefix}-trading-green"
    DeploymentColor = "green"
  })
}

# ─── Listener Rules (Path-based Routing) ──────────────
resource "aws_lb_listener_rule" "react_app" {
  count        = var.ssl_certificate_arn != "" ? 1 : 0
  listener_arn = aws_lb_listener.https[0].arn
  priority     = 100

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.react_blue.arn
  }

  condition {
    path_pattern {
      values = ["/*"]
    }
  }

  condition {
    host_header {
      values = ["app.${var.environment}.*"]
    }
  }

  tags = var.tags

  lifecycle {
    # Target group ARN changes during blue-green switch
    ignore_changes = [action]
  }
}

resource "aws_lb_listener_rule" "trading_app" {
  count        = var.ssl_certificate_arn != "" ? 1 : 0
  listener_arn = aws_lb_listener.https[0].arn
  priority     = 200

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.trading_blue.arn
  }

  condition {
    path_pattern {
      values = ["/api/trading/*", "/api/v1/trading/*"]
    }
  }

  tags = var.tags

  lifecycle {
    ignore_changes = [action]
  }
}

# ─── WAF (Web Application Firewall) ───────────────────
resource "aws_wafv2_web_acl" "main" {
  count = var.enable_waf ? 1 : 0

  name        = "${local.name_prefix}-waf"
  description = "WAF for ALB - ${local.name_prefix}"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  # AWS Managed Rules - Common Rule Set
  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 1

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name_prefix}-common-rules"
      sampled_requests_enabled   = true
    }
  }

  # SQL Injection Protection
  rule {
    name     = "AWSManagedRulesSQLiRuleSet"
    priority = 2

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesSQLiRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name_prefix}-sqli-rules"
      sampled_requests_enabled   = true
    }
  }

  # Rate Limiting
  rule {
    name     = "RateLimitRule"
    priority = 3

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit              = 2000
        aggregate_key_type = "IP"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.name_prefix}-rate-limit"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.name_prefix}-waf"
    sampled_requests_enabled   = true
  }

  tags = var.tags
}

resource "aws_wafv2_web_acl_association" "main" {
  count = var.enable_waf ? 1 : 0

  resource_arn = aws_lb.main.arn
  web_acl_arn  = aws_wafv2_web_acl.main[0].arn
}

# ─── Outputs ───────────────────────────────────────────
output "alb_dns_name" { value = aws_lb.main.dns_name }
output "alb_arn" { value = aws_lb.main.arn }
output "alb_arn_suffix" { value = aws_lb.main.arn_suffix }
output "alb_zone_id" { value = aws_lb.main.zone_id }

output "react_app_blue_tg_arn" { value = aws_lb_target_group.react_blue.arn }
output "react_app_green_tg_arn" { value = aws_lb_target_group.react_green.arn }
output "react_app_target_group_arns" {
  value = [aws_lb_target_group.react_blue.arn, aws_lb_target_group.react_green.arn]
}

output "trading_app_blue_tg_arn" { value = aws_lb_target_group.trading_blue.arn }
output "trading_app_green_tg_arn" { value = aws_lb_target_group.trading_green.arn }
output "trading_app_target_group_arns" {
  value = [aws_lb_target_group.trading_blue.arn, aws_lb_target_group.trading_green.arn]
}
