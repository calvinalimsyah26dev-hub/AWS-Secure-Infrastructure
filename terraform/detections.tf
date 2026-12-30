# Phase 2 rebuilt as code: SNS alert topics + EventBridge detection rules
# in TWO Regions, using the AWS provider v6 per-resource `region` argument.
#
# Why two Regions: root sign-ins and IAM (global service) events are
# delivered in us-east-1, while your trail and network live in Sydney.

locals {
  detection_regions = {
    sydney   = var.region  # ap-southeast-2
    virginia = "us-east-1" # global events: root, IAM
  }

  failed_signin_pattern = jsonencode({
    source        = ["aws.signin"]
    "detail-type" = ["AWS Console Sign In via CloudTrail"]
    detail = {
      eventName        = ["ConsoleLogin"]
      responseElements = { ConsoleLogin = ["Failure"] }
    }
  })

  detections = {
    "root-activity" = {
      region_key  = "virginia"
      description = "Root user signed in or made an API call (MITRE T1078.004)"
      pattern = jsonencode({
        "detail-type" = ["AWS API Call via CloudTrail", "AWS Console Sign In via CloudTrail"]
        detail        = { userIdentity = { type = ["Root"] } }
      })
    }

    "iam-changes" = {
      region_key  = "virginia"
      description = "Sensitive IAM changes (MITRE T1098 / T1136.003)"
      pattern = jsonencode({
        source        = ["aws.iam"]
        "detail-type" = ["AWS API Call via CloudTrail"]
        detail = {
          eventSource = ["iam.amazonaws.com"]
          eventName = [
            "CreateUser", "DeleteUser", "CreateLoginProfile", "UpdateLoginProfile",
            "CreateAccessKey", "AddUserToGroup", "CreateRole", "UpdateAssumeRolePolicy",
            "AttachUserPolicy", "AttachGroupPolicy", "AttachRolePolicy",
            "PutUserPolicy", "PutGroupPolicy", "PutRolePolicy",
            "DeactivateMFADevice", "DeleteVirtualMFADevice"
          ]
        }
      })
    }

    "failed-signin-virginia" = {
      region_key  = "virginia"
      description = "Failed console sign-in recorded in us-east-1 (MITRE T1110)"
      pattern     = local.failed_signin_pattern
    }

    "failed-signin-sydney" = {
      region_key  = "sydney"
      description = "Failed console sign-in recorded in ap-southeast-2 (MITRE T1110)"
      pattern     = local.failed_signin_pattern
    }

    "cloudtrail-tampering" = {
      region_key  = "sydney"
      description = "CloudTrail stopped, deleted or changed (MITRE T1562.008)"
      pattern = jsonencode({
        source        = ["aws.cloudtrail"]
        "detail-type" = ["AWS API Call via CloudTrail"]
        detail = {
          eventSource = ["cloudtrail.amazonaws.com"]
          eventName   = ["StopLogging", "DeleteTrail", "UpdateTrail", "PutEventSelectors"]
        }
      })
    }

    "network-changes" = {
      region_key  = "sydney"
      description = "Firewall, route or flow log changes (MITRE T1562.007)"
      pattern = jsonencode({
        source        = ["aws.ec2"]
        "detail-type" = ["AWS API Call via CloudTrail"]
        detail = {
          eventSource = ["ec2.amazonaws.com"]
          eventName = [
            "AuthorizeSecurityGroupIngress", "AuthorizeSecurityGroupEgress",
            "CreateNetworkAclEntry", "ReplaceNetworkAclEntry", "DeleteNetworkAclEntry",
            "CreateRoute", "ReplaceRoute", "AttachInternetGateway", "DeleteFlowLogs"
          ]
        }
      })
    }
  }
}

# ---------- SNS alert topic + email subscription in each Region ----------

resource "aws_sns_topic" "alerts" {
  #checkov:skip=CKV_AWS_26:EventBridge cannot publish to topics encrypted with the AWS managed SNS key; a customer managed key would add cost
  for_each = local.detection_regions

  region = each.value
  name   = "${var.name_prefix}-security-alerts"

  tags = { Name = "${var.name_prefix}-security-alerts" }
}

# Only EventBridge rules in THIS account whose names start with the
# project prefix may publish (protects against the "confused deputy" problem).
data "aws_iam_policy_document" "alerts_topic" {
  for_each = local.detection_regions

  statement {
    sid       = "AllowEventBridgeRulesToPublish"
    effect    = "Allow"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts[each.key].arn]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:events:${each.value}:${data.aws_caller_identity.current.account_id}:rule/${var.name_prefix}-*"]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  for_each = local.detection_regions

  region = each.value
  arn    = aws_sns_topic.alerts[each.key].arn
  policy = data.aws_iam_policy_document.alerts_topic[each.key].json
}

# You must click "Confirm subscription" in each email AWS sends.
resource "aws_sns_topic_subscription" "alerts_email" {
  for_each = local.detection_regions

  region    = each.value
  topic_arn = aws_sns_topic.alerts[each.key].arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ---------- EventBridge detection rules ----------

resource "aws_cloudwatch_event_rule" "detections" {
  for_each = local.detections

  region        = local.detection_regions[each.value.region_key]
  name          = "${var.name_prefix}-${each.key}"
  description   = each.value.description
  event_pattern = each.value.pattern

  tags = { Name = "${var.name_prefix}-${each.key}" }
}

resource "aws_cloudwatch_event_target" "detections_to_sns" {
  for_each = local.detections

  region    = local.detection_regions[each.value.region_key]
  rule      = aws_cloudwatch_event_rule.detections[each.key].name
  target_id = "send-to-sns"
  arn       = aws_sns_topic.alerts[each.value.region_key].arn
}
