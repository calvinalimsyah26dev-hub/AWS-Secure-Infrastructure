output "vpc_id" {
  description = "ID of the Terraform-built VPC."
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "private_app_security_group_id" {
  value = aws_security_group.private_app.id
}

output "flow_logs_bucket" {
  value = aws_s3_bucket.flow_logs.bucket
}

output "alert_topic_arns" {
  description = "SNS alert topic ARN in each Region."
  value       = { for k, t in aws_sns_topic.alerts : k => t.arn }
}

output "detection_rule_names" {
  description = "Names of the EventBridge detection rules."
  value       = [for r in aws_cloudwatch_event_rule.detections : r.name]
}

output "app_server_instance_id" {
  description = "Instance ID of the private app server."
  value       = aws_instance.app_server.id
}

output "app_data_bucket" {
  description = "Name of the encrypted app data bucket."
  value       = aws_s3_bucket.app_data.bucket
}

output "app_data_kms_key_arn" {
  description = "ARN of the KMS key that encrypts the data bucket."
  value       = aws_kms_key.app_data.arn
}

output "ssm_endpoints_enabled" {
  description = "Whether the Systems Manager endpoints currently exist."
  value       = var.enable_ssm_endpoints
}