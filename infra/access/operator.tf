# The day-to-day lab user, and exactly what it may do: enough to apply and destroy infra/level0,
# log in with Session Manager, and read CloudTrail. Nothing else. It may NOT create or change
# IAM roles: the server's role is made by the admin in server-role.tf.
#
# Same pattern as gt71 -> Admin -> AdministratorAccess:
#   sre-lab-operator -> sre-lab-operators (group) -> sre-lab-operator (policy below)
#
# No access key in Terraform on purpose: its secret would be saved in plain text in terraform.tfstate.
# You create the key once with the AWS CLI instead.

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  ec2_arn    = "arn:aws:ec2:${var.region}:${local.account_id}"
}

resource "aws_iam_user" "operator" {
  name = var.operator_name

  # SSM Run As (run-as.tf): Session Manager logs this user in as the Linux user named here,
  # instead of the shared ssm-user. Ansible creates that Linux user on the server.
  tags = {
    SSMSessionRunAs = var.operator_name
  }
}

resource "aws_iam_group" "operators" {
  name = "sre-lab-operators"
}

resource "aws_iam_user_group_membership" "operator" {
  user   = aws_iam_user.operator.name
  groups = [aws_iam_group.operators.name]
}

resource "aws_iam_policy" "operator" {
  name        = "sre-lab-operator"
  description = "Least privilege for the SRE lab: run infra/level0, Session Manager, read CloudTrail."
  policy      = data.aws_iam_policy_document.operator.json
}

resource "aws_iam_group_policy_attachment" "operator" {
  group      = aws_iam_group.operators.name
  policy_arn = aws_iam_policy.operator.arn
}

data "aws_iam_policy_document" "operator" {

  # ---------------------------------------------------------------- EC2 -----
  # Looking is free and harmless, and Terraform describes everything before and after
  # each change. Describe* = every EC2 action whose name starts with Describe.
  statement {
    sid       = "Ec2ReadAnything"
    actions   = ["ec2:Describe*"]
    resources = ["*"]
  }

  # Security group, its rules, the key pair, tags, and stopping/terminating instances.
  # Only in our one region (aws:RequestedRegion), so nothing gets created somewhere you never look.
  statement {
    sid = "Ec2ChangeLabThingsInOneRegion"
    actions = [
      "ec2:CreateSecurityGroup",
      "ec2:DeleteSecurityGroup",
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupEgress",
      "ec2:ModifySecurityGroupRules",
      "ec2:ImportKeyPair",
      "ec2:DeleteKeyPair",
      "ec2:CreateTags",
      "ec2:DeleteTags",
      "ec2:StartInstances",
      "ec2:StopInstances",
      "ec2:RebootInstances",
      "ec2:TerminateInstances",
      "ec2:ModifyInstanceAttribute",
      "ec2:ModifyInstanceMetadataOptions",
    ]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  # Launching an instance touches several things at once (the instance, its disk, its network card,
  # the subnet, security group, key pair, image). AWS checks RunInstances against EACH of them.
  # This statement covers the instance itself, and only allows small sizes (cost guard).
  statement {
    sid       = "Ec2LaunchOnlySmallInstances"
    actions   = ["ec2:RunInstances"]
    resources = ["${local.ec2_arn}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:InstanceType"
      values   = var.allowed_instance_types
    }
  }

  # ...and this one covers everything else a launch touches. It has to be separate: the
  # ec2:InstanceType check above only exists for the instance, so on a disk it would always fail.
  statement {
    sid     = "Ec2LaunchNeedsTheseToo"
    actions = ["ec2:RunInstances"]
    resources = [
      "arn:aws:ec2:${var.region}::image/*",
      "${local.ec2_arn}:subnet/*",
      "${local.ec2_arn}:network-interface/*",
      "${local.ec2_arn}:security-group/*",
      "${local.ec2_arn}:key-pair/*",
      "${local.ec2_arn}:volume/*",
    ]
  }

  # ---------------------------------------------------------------- SSM -----
  # data "aws_ssm_parameter" "al2023" in level0 reads the latest Amazon Linux image ID.
  # Only AWS's own public parameters (/aws/service/...), not any secrets stored in this account.
  statement {
    sid       = "SsmReadPublicAmiParameter"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = ["arn:aws:ssm:${var.region}::parameter/aws/service/*"]
  }

  # Session Manager: open a shell on lab instances.
  statement {
    sid     = "SsmStartSession"
    actions = ["ssm:StartSession"]
    resources = [
      "${local.ec2_arn}:instance/*",
      "arn:aws:ssm:${var.region}:${local.account_id}:document/SSM-SessionManagerRunShell",
    ]
  }

  # Only end or resume YOUR OWN sessions. Session IDs start with the user name.
  # $${aws:username} is written with $$ so Terraform leaves it alone and AWS fills it in.
  statement {
    sid       = "SsmManageOwnSessions"
    actions   = ["ssm:TerminateSession", "ssm:ResumeSession"]
    resources = ["arn:aws:ssm:${var.region}:${local.account_id}:session/$${aws:username}-*"]
  }

  statement {
    sid = "SsmReadSessionInfo"
    actions = [
      "ssm:DescribeSessions",
      "ssm:DescribeInstanceInformation",
      "ssm:GetConnectionStatus",
    ]
    resources = ["*"]
  }

  # ---------------------------------------------------------------- IAM -----
  # The dangerous part. Until 2026-11-21 the operator created the server's role itself, behind
  # three fences (name sre-lab-*, attach only the SSM policy, PassRole only to EC2). A security
  # review found a hole: CreateRole also sets the TRUST policy, so the operator could make a role
  # that trusts the operator and switch into it. Fix: the admin now creates the role once
  # (server-role.tf), and the operator gets NO role-writing actions at all. Not CreateRole,
  # not AttachRolePolicy, not PutRolePolicy (inline policies, which would let you type
  # "Allow * on *" straight into a role).

  # Read-only: level0 looks the instance profile up by name, and Terraform reads the role behind it.
  statement {
    sid     = "IamReadServerRoleOnly"
    actions = ["iam:GetRole", "iam:GetInstanceProfile"]
    resources = [
      aws_iam_role.web.arn,
      aws_iam_instance_profile.web.arn,
    ]
  }

  # PassRole: may hand THIS ONE role ONLY to EC2. Not to Lambda, not to anything else.
  statement {
    sid       = "IamPassServerRoleToEc2Only"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.web.arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  # --------------------------------------------------------- CloudTrail -----
  # Read the account's activity history (who did what), as in the Nov 20 drill.
  statement {
    sid       = "CloudTrailRead"
    actions   = ["cloudtrail:LookupEvents"]
    resources = ["*"]
  }
}
