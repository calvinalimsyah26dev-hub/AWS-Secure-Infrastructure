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
