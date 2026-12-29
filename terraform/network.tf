# Phase 3 rebuilt as code: VPC, public/private subnets, routing,
# S3 gateway endpoint, locked-down security groups, NACL and flow logs.

data "aws_availability_zones" "available" {
  #checkov:skip=CKV_AWS_394:Only the first two AZs are used via slice(), so new AZs do not change the result
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

# ---------- VPC and internet gateway ----------

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.name_prefix}-vpc" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.name_prefix}-igw" }
}

# ---------- Subnets (2 public, 2 private, across 2 AZs) ----------
# Public:  10.1.0.0/24,  10.1.1.0/24
# Private: 10.1.10.0/24, 10.1.11.0/24

resource "aws_subnet" "public" {
  count = 2

  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = false # nothing gets a public IP by accident

  tags = { Name = "${var.name_prefix}-public-${local.azs[count.index]}" }
}

resource "aws_subnet" "private" {
  count = 2

  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index + 10)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = false

  tags = { Name = "${var.name_prefix}-private-${local.azs[count.index]}" }
}

# ---------- Route tables ----------

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "${var.name_prefix}-rtb-public" }
}

resource "aws_route_table_association" "public" {
  count = 2

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# Private route table: deliberately NO 0.0.0.0/0 route (no internet access).
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.name_prefix}-rtb-private" }
}

resource "aws_route_table_association" "private" {
  count = 2

  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}

# Free gateway endpoint: private subnets reach S3 without the internet.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]

  tags = { Name = "${var.name_prefix}-s3-gateway-endpoint" }
}

# ---------- Security groups ----------

# Takes control of the VPC's default security group and removes ALL its
# rules (CIS best practice), because no ingress/egress blocks are given.
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.name_prefix}-default-sg-locked" }
}

# For the private server in Part C: no inbound rules at all, HTTPS out only.
# Terraform removes AWS's default "allow all outbound" rule on creation.
resource "aws_security_group" "private_app" {
  #checkov:skip=CKV2_AWS_5:Attached to the EC2 instance in Part 5C
  name        = "${var.name_prefix}-private-app-sg"
  description = "No inbound access. Outbound HTTPS only."
  vpc_id      = aws_vpc.main.id

  ingress = [] # explicitly: NO inbound rules. Terraform removes any added by hand.

  tags = { Name = "${var.name_prefix}-private-app-sg" }
}

resource "aws_vpc_security_group_egress_rule" "private_app_https" {
  security_group_id = aws_security_group.private_app.id
  description       = "HTTPS out for AWS APIs"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

# ---------- Network ACL (second firewall layer) ----------

resource "aws_network_acl" "main" {
  vpc_id     = aws_vpc.main.id
  subnet_ids = concat(aws_subnet.public[*].id, aws_subnet.private[*].id)

  tags = { Name = "${var.name_prefix}-nacl" }
}

resource "aws_network_acl_rule" "deny_ssh_inbound" {
  network_acl_id = aws_network_acl.main.id
  rule_number    = 100
  egress         = false
  protocol       = "tcp"
  rule_action    = "deny"
  cidr_block     = "0.0.0.0/0"
  from_port      = 22
  to_port        = 22
}

resource "aws_network_acl_rule" "deny_rdp_inbound" {
  network_acl_id = aws_network_acl.main.id
  rule_number    = 110
  egress         = false
  protocol       = "tcp"
  rule_action    = "deny"
  cidr_block     = "0.0.0.0/0"
  from_port      = 3389
  to_port        = 3389
}

resource "aws_network_acl_rule" "allow_all_inbound" {
  #checkov:skip=CKV_AWS_352:Rules 100 and 110 deny SSH/RDP first; this rule allows the rest
  #checkov:skip=CKV_AWS_229:FTP has no listener; security groups block all inbound
  #checkov:skip=CKV_AWS_230:FTP has no listener; security groups block all inbound
  #checkov:skip=CKV_AWS_231:Port 3389 is denied by rule 110, which is evaluated first
  #checkov:skip=CKV_AWS_232:Port 22 is denied by rule 100, which is evaluated first
  network_acl_id = aws_network_acl.main.id
  rule_number    = 200
  egress         = false
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
}

resource "aws_network_acl_rule" "allow_all_outbound" {
  network_acl_id = aws_network_acl.main.id
  rule_number    = 100
  egress         = true
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
}

# ---------- VPC Flow Logs to a dedicated, locked-down S3 bucket ----------

resource "aws_s3_bucket" "flow_logs" {
  #checkov:skip=CKV_AWS_18:Access logging for a log bucket would need another log bucket (lab cost trade-off)
  #checkov:skip=CKV_AWS_144:Cross-region replication not needed for a lab
  #checkov:skip=CKV2_AWS_62:No event notifications needed for flow logs
  #checkov:skip=CKV_AWS_145:SSE-S3 is used for flow logs to avoid another KMS key cost
  bucket        = "${var.name_prefix}-flow-logs-${data.aws_caller_identity.current.account_id}"
  force_destroy = true # lets `terraform destroy` remove it even with logs inside (lab only)

  tags = { Name = "${var.name_prefix}-flow-logs" }
}

resource "aws_s3_bucket_public_access_block" "flow_logs" {
  bucket                  = aws_s3_bucket.flow_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_flow_log" "main" {
  vpc_id                   = aws_vpc.main.id
  traffic_type             = "ALL"
  log_destination_type     = "s3"
  log_destination          = aws_s3_bucket.flow_logs.arn
  max_aggregation_interval = 600

  tags = { Name = "${var.name_prefix}-flow-log" }
}

resource "aws_s3_bucket_lifecycle_configuration" "flow_logs" {
  bucket = aws_s3_bucket.flow_logs.id

  rule {
    id     = "expire-old-flow-logs"
    status = "Enabled"
    filter {}

    expiration {
      days = 90
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}