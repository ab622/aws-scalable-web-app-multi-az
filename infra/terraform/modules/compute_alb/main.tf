locals {
  prefix          = "${var.project_name}-${var.environment}"
  has_domain      = var.domain_name != "" && var.hosted_zone_id != ""
  has_certificate = var.certificate_arn != ""
  active_listener = local.has_certificate ? aws_lb_listener.https[0].arn : aws_lb_listener.http.arn
  scheme          = local.has_certificate ? "https" : "http"
  entry_host      = local.has_domain ? var.domain_name : aws_lb.app.dns_name
}

data "aws_region" "current" {}
data "aws_partition" "current" {}

data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# ==============================================================================
# AWS WAFv2 Regional Web ACL (OWASP Top 10 + Per-IP Rate Limiting)
# ==============================================================================
resource "aws_wafv2_web_acl" "alb" {
  name        = "${local.prefix}-alb-waf"
  scope       = "REGIONAL"
  description = "OWASP Top 10 managed rule sets and per-IP rate limiting for CloudPulse ALB"

  default_action {
    allow {}
  }

  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 10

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
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.prefix}-waf-common"
    }
  }

  rule {
    name     = "AWSManagedRulesSQLiRuleSet"
    priority = 20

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
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.prefix}-waf-sqli"
    }
  }

  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 30

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.prefix}-waf-bad-inputs"
    }
  }

  rule {
    name     = "AWSManagedRulesAmazonIpReputationList"
    priority = 40

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesAmazonIpReputationList"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.prefix}-waf-ip-reputation"
    }
  }

  rule {
    name     = "RateLimitPerSourceIP"
    priority = 50

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit              = var.waf_rate_limit_per_5min
        aggregate_key_type = "IP"
      }
    }

    visibility_config {
      sampled_requests_enabled   = true
      cloudwatch_metrics_enabled = true
      metric_name                = "${local.prefix}-waf-rate-limit"
    }
  }

  visibility_config {
    sampled_requests_enabled   = true
    cloudwatch_metrics_enabled = true
    metric_name                = "${local.prefix}-waf"
  }
}

# ==============================================================================
# Application Load Balancer, Target Group & Layer 7 Listener Rules
# ==============================================================================
resource "aws_lb" "app" {
  name                       = "${local.prefix}-alb"
  internal                   = false
  load_balancer_type         = "application"
  ip_address_type            = "ipv4"
  subnets                    = var.public_subnet_ids
  security_groups            = [var.alb_security_group_id]
  drop_invalid_header_fields = true
  idle_timeout               = 60
  enable_deletion_protection = false

  tags = {
    Name = "${local.prefix}-alb"
  }
}

resource "aws_wafv2_web_acl_association" "alb" {
  resource_arn = aws_lb.app.arn
  web_acl_arn  = aws_wafv2_web_acl.alb.arn
}

resource "aws_lb_target_group" "app" {
  name                 = "${local.prefix}-tg"
  vpc_id               = var.vpc_id
  protocol             = "HTTP"
  port                 = var.app_port
  target_type          = "instance"
  deregistration_delay = 30

  health_check {
    enabled             = true
    protocol            = "HTTP"
    path                = "/health"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }

  stickiness {
    enabled = false
    type    = "lb_cookie"
  }

  tags = {
    Name = "${local.prefix}-tg"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = local.has_certificate ? "redirect" : "forward"
    target_group_arn = local.has_certificate ? null : aws_lb_target_group.app.arn

    dynamic "redirect" {
      for_each = local.has_certificate ? [1] : []
      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }
}

resource "aws_lb_listener" "https" {
  count             = local.has_certificate ? 1 : 0
  load_balancer_arn = aws_lb.app.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

resource "aws_lb_listener_rule" "block_admin" {
  listener_arn = local.active_listener
  priority     = 10

  condition {
    path_pattern {
      values = ["/admin", "/admin/*"]
    }
  }

  action {
    type = "fixed-response"

    fixed_response {
      status_code  = "403"
      content_type = "application/json"
      message_body = "{\"error\":\"forbidden\",\"message\":\"Administrative paths are blocked at the ALB layer.\"}"
    }
  }
}

resource "aws_lb_listener_rule" "api_route" {
  listener_arn = local.active_listener
  priority     = 20

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

# ==============================================================================
# IAM Role & Instance Profile (SSM Session Manager + Least-Privilege Secrets)
# ==============================================================================
resource "aws_iam_role" "ec2" {
  name = "${local.prefix}-ec2-role"

  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "cw_agent" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_role_policy" "app_runtime_access" {
  name = "ReadRdsManagedSecretOnly"
  role = aws_iam_role.ec2.id

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadDbSecret"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = var.db_master_secret_arn
      },
      {
        Sid      = "ReadStaticArtifactBundle"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "arn:${data.aws_partition.current.partition}:s3:::${var.static_bucket_name}/releases/*"
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2" {
  name = "${local.prefix}-ec2-profile"
  role = aws_iam_role.ec2.name
}

# ==============================================================================
# Hardened EC2 Launch Template (AL2023, IMDSv2 Required, Encrypted gp3, No SSH)
# ==============================================================================
resource "aws_launch_template" "app" {
  name                   = "${local.prefix}-lt"
  description            = "CloudPulse AL2023 immutable-style launch template"
  image_id               = data.aws_ssm_parameter.al2023_ami.value
  instance_type          = var.instance_type
  vpc_security_group_ids = [var.app_security_group_id]
  update_default_version = true

  iam_instance_profile {
    arn = aws_iam_instance_profile.ec2.arn
  }

  monitoring {
    enabled = true
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_type           = "gp3"
      volume_size           = 20
      encrypted             = true
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name        = "${local.prefix}-app"
      Project     = var.project_name
      Environment = var.environment
    }
  }

  user_data = base64encode(templatefile("${path.module}/user_data.sh.tftpl", {
    aws_region        = data.aws_region.current.name
    environment       = var.environment
    static_bucket     = var.static_bucket_name
    db_endpoint       = var.db_endpoint_address
    db_port           = var.db_endpoint_port
    db_name           = var.db_name
    db_secret_arn     = var.db_master_secret_arn
    cloudfront_domain = var.cloudfront_domain_name
    app_port          = var.app_port
  }))
}

# ==============================================================================
# Multi-AZ Auto Scaling Group + Target Tracking & Step Scaling Policies
# ==============================================================================
resource "aws_autoscaling_group" "app" {
  name                      = "${local.prefix}-asg"
  vpc_zone_identifier       = var.app_subnet_ids
  min_size                  = var.min_size
  desired_capacity          = var.desired_capacity
  max_size                  = var.max_size
  target_group_arns         = [aws_lb_target_group.app.arn]
  health_check_type         = "ELB"
  health_check_grace_period = 300
  default_instance_warmup   = 180

  launch_template {
    id      = aws_launch_template.app.id
    version = "$Latest"
  }

  enabled_metrics = [
    "GroupInServiceInstances",
    "GroupPendingInstances",
    "GroupTotalInstances"
  ]

  tag {
    key                 = "Name"
    value               = "${local.prefix}-app"
    propagate_at_launch = true
  }

  tag {
    key                 = "Project"
    value               = var.project_name
    propagate_at_launch = true
  }

  tag {
    key                 = "Environment"
    value               = var.environment
    propagate_at_launch = true
  }
}

resource "aws_autoscaling_policy" "cpu_target_tracking" {
  name                   = "${local.prefix}-cpu-target-tracking"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value     = var.target_cpu_utilization
    disable_scale_in = false
  }
}

resource "aws_autoscaling_policy" "step_scale_out" {
  name                      = "${local.prefix}-request-burst-scale-out"
  autoscaling_group_name    = aws_autoscaling_group.app.name
  policy_type               = "StepScaling"
  adjustment_type           = "ChangeInCapacity"
  metric_aggregation_type   = "Average"
  estimated_instance_warmup = 180

  step_adjustment {
    metric_interval_lower_bound = "0"
    metric_interval_upper_bound = "200"
    scaling_adjustment          = 1
  }

  step_adjustment {
    metric_interval_lower_bound = "200"
    scaling_adjustment          = 2
  }
}

resource "aws_autoscaling_policy" "step_scale_in" {
  name                    = "${local.prefix}-request-low-scale-in"
  autoscaling_group_name  = aws_autoscaling_group.app.name
  policy_type             = "StepScaling"
  adjustment_type         = "ChangeInCapacity"
  metric_aggregation_type = "Average"

  step_adjustment {
    metric_interval_upper_bound = "0"
    scaling_adjustment          = -1
  }
}

# ==============================================================================
# Optional Route 53 Alias DNS Record & Endpoint Health Check
# ==============================================================================
resource "aws_route53_record" "app_alias" {
  count   = local.has_domain ? 1 : 0
  zone_id = var.hosted_zone_id
  name    = var.domain_name
  type    = "A"

  alias {
    name                   = aws_lb.app.dns_name
    zone_id                = aws_lb.app.zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_health_check" "alb" {
  count             = local.has_domain ? 1 : 0
  type              = local.has_certificate ? "HTTPS" : "HTTP"
  fqdn              = var.domain_name
  port              = local.has_certificate ? 443 : 80
  resource_path     = "/health"
  request_interval  = 30
  failure_threshold = 3
  measure_latency   = true

  tags = {
    Name = "${local.prefix}-r53-hc"
  }
}
