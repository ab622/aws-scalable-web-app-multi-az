output "application_url" {
  value = "${local.scheme}://${local.entry_host}"
}

output "alb_dns_name" {
  value = aws_lb.app.dns_name
}

output "alb_arn_suffix" {
  value = aws_lb.app.arn_suffix
}

output "target_group_arn_suffix" {
  value = aws_lb_target_group.app.arn_suffix
}

output "asg_name" {
  value = aws_autoscaling_group.app.name
}

output "waf_web_acl_name" {
  value = aws_wafv2_web_acl.alb.name
}

output "step_scale_out_policy_arn" {
  value = aws_autoscaling_policy.step_scale_out.arn
}

output "step_scale_in_policy_arn" {
  value = aws_autoscaling_policy.step_scale_in.arn
}
