variable "region" {
  description = "Main AWS Region for this project."
  type        = string
  default     = "ap-southeast-2"
}

variable "name_prefix" {
  description = "Prefix for resource names, so Terraform-built resources are easy to tell apart from console-built ones."
  type        = string
  default     = "tf-secure"
}

variable "vpc_cidr" {
  description = "IP range for the Terraform VPC. Different from the console VPC (10.0.0.0/16) so the two never clash."
  type        = string
  default     = "10.1.0.0/16"
}

variable "alert_email" {
  description = "Email address that receives security alerts. Set it in terraform.tfvars (not committed to Git)."
  type        = string
  sensitive   = true
}

variable "enable_ssm_endpoints" {
  description = "Create the 3 Systems Manager interface endpoints (hourly cost). Turn on only while you use the server."
  type        = bool
  default     = false
}

