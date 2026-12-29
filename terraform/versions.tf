# Terraform and provider versions, plus where Terraform keeps its state.

terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Remote state in S3 with native S3 locking (no DynamoDB table needed).
  # The bucket is created once by hand (see Phase 5 Step 4) because
  # Terraform can't store its state in a bucket it hasn't created yet.
  backend "s3" {
    bucket       = "tfstate-315549822284-apse2"
    key          = "secure-infra/terraform.tfstate"
    region       = "ap-southeast-2"
    encrypt      = true
    use_lockfile = true
  }
}
