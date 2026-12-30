# Phase 4 rebuilt as code: KMS key, encrypted S3 bucket, least-privilege
# server role, Systems Manager endpoints (switchable) and a private server
# with no public IP, no SSH key, IMDSv2 only and an encrypted disk.

locals {
  account_id       = data.aws_caller_identity.current.account_id
  data_bucket_name = "${var.name_prefix}-app-data-${local.account_id}"
  ssm_services     = var.enable_ssm_endpoints ? toset(["ssm", "ssmmessages", "ec2messages"]) : toset([])
}

# =====================================================================
# IAM: the server's role (no access keys, ever)
# =====================================================================

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app_server" {
  name               = "${var.name_prefix}-ec2-ssm-role"
  description        = "Private app server: Systems Manager access + read/write to one bucket."
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "app_server_ssm" {
  role       = aws_iam_role.app_server.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Least privilege: list ONE bucket, read/write its objects. No delete.
data "aws_iam_policy_document" "app_data_rw" {
  statement {
    sid       = "ListOnlyThisBucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.app_data.arn]
  }

  statement {
    sid       = "ReadWriteObjectsInThisBucket"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.app_data.arn}/*"]
  }
}

resource "aws_iam_policy" "app_data_rw" {
  name        = "${var.name_prefix}-s3-app-data-rw"
  description = "Read/write objects in the app data bucket only."
  policy      = data.aws_iam_policy_document.app_data_rw.json
}

resource "aws_iam_role_policy_attachment" "app_server_data" {
  role       = aws_iam_role.app_server.name
  policy_arn = aws_iam_policy.app_data_rw.arn
}

resource "aws_iam_instance_profile" "app_server" {
  name = "${var.name_prefix}-ec2-ssm-profile"
  role = aws_iam_role.app_server.name
}

# =====================================================================
# KMS: customer managed key for the data bucket
# =====================================================================

data "aws_iam_policy_document" "app_data_key" {
  #checkov:skip=CKV_AWS_111:In a KMS key policy, Resource "*" means this key only, not every resource
  #checkov:skip=CKV_AWS_356:In a KMS key policy, Resource "*" means this key only, not every resource
  #checkov:skip=CKV_AWS_109:Root statement is the AWS-recommended default so the account can never be locked out of the key
  # Standard statement: lets IAM policies in this account manage the key
  # (so AdminRole keeps control and you can never lock yourself out).
  statement {
    sid       = "EnableAccountIamPermissions"
    effect    = "Allow"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
  }

  # Key policy grants the server role permission to USE the key for data.
  # S3 needs BOTH this and the IAM policy to allow access (defence in depth).
  statement {
    sid       = "AllowAppServerToUseKey"
    effect    = "Allow"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.app_server.arn]
    }
  }
}

resource "aws_kms_key" "app_data" {
  description             = "Encrypts objects in the ${local.data_bucket_name} bucket"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.app_data_key.json
}

resource "aws_kms_alias" "app_data" {
  name          = "alias/${var.name_prefix}-app-data-key"
  target_key_id = aws_kms_key.app_data.key_id
}

# =====================================================================
# S3: encrypted, versioned, private, HTTPS-only data bucket
# =====================================================================

resource "aws_s3_bucket" "app_data" {
  #checkov:skip=CKV_AWS_18:Access logging would need another log bucket (lab cost trade-off)
  #checkov:skip=CKV_AWS_144:Cross-region replication not needed for a lab
  #checkov:skip=CKV2_AWS_62:No event notifications needed for this lab
  bucket        = local.data_bucket_name
  force_destroy = true # lab only: lets `terraform destroy` remove it with objects inside
}

resource "aws_s3_bucket_public_access_block" "app_data" {
  bucket                  = aws_s3_bucket.app_data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "app_data" {
  bucket = aws_s3_bucket.app_data.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "app_data" {
  bucket = aws_s3_bucket.app_data.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.app_data.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "app_data" {
  bucket = aws_s3_bucket.app_data.id

  rule {
    id     = "tidy-old-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "app_data_bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.app_data.arn, "${aws_s3_bucket.app_data.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "app_data" {
  bucket = aws_s3_bucket.app_data.id
  policy = data.aws_iam_policy_document.app_data_bucket.json

  # Apply the public access block first so the policy is never briefly exposed.
  depends_on = [aws_s3_bucket_public_access_block.app_data]
}

# =====================================================================
# Systems Manager interface endpoints (cost: hourly, so switchable)
# Turn on:  terraform apply -var="enable_ssm_endpoints=true"
# Turn off: terraform apply            (default is false)
# =====================================================================

resource "aws_security_group" "vpc_endpoints" {
  name        = "${var.name_prefix}-vpce-sg"
  description = "HTTPS from inside the VPC to AWS interface endpoints"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.name_prefix}-vpce-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "vpc_endpoints_https" {
  security_group_id = aws_security_group.vpc_endpoints.id
  description       = "HTTPS from inside the VPC"
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_endpoint" "ssm" {
  for_each = local.ssm_services

  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  subnet_ids          = [aws_subnet.private[0].id] # one AZ only, to halve the cost
  security_group_ids  = [aws_security_group.vpc_endpoints.id]

  tags = { Name = "${var.name_prefix}-${each.key}-endpoint" }
}

# =====================================================================
# EC2: the private app server
# =====================================================================

# Always the latest Amazon Linux 2023 AMI (published by AWS).
data "aws_ssm_parameter" "al2023_ami" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "app_server" {
  #checkov:skip=CKV_AWS_126:Detailed monitoring costs extra; not needed for a lab
  ami                         = data.aws_ssm_parameter.al2023_ami.insecure_value
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.private[0].id # same AZ as the endpoints
  vpc_security_group_ids      = [aws_security_group.private_app.id]
  iam_instance_profile        = aws_iam_instance_profile.app_server.name
  associate_public_ip_address = false # no public IP
  ebs_optimized               = true
  # No key_name: there is no SSH key at all. Access is via Session Manager.

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only (blocks SSRF credential theft)
    http_put_response_hop_limit = 1
  }

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  tags = { Name = "${var.name_prefix}-app-server" }

  lifecycle {
    # A newer AMI is published regularly; don't rebuild the server each time.
    ignore_changes = [ami]
  }
}
