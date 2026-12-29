provider "aws" {
  region = var.region

  # Every resource Terraform creates gets these tags automatically,
  # so you can always tell what Terraform manages.
  default_tags {
    tags = {
      Project   = "secure-aws-infrastructure"
      ManagedBy = "terraform"
    }
  }
}

# Used to build globally unique bucket names from your account ID.
data "aws_caller_identity" "current" {}
