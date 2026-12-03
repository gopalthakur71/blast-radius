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

  # ABAC (2026-11-23): every write below is fenced by the tag Project = sre-lab.
  # Until today these actions ran on Resource "*" with only a region check, so the operator could
  # change ANY security group or instance in us-east-1 (proved: added a rule to "not-the-lab").
  # Three parts, all needed:
  #   1. Existing things: touch them only if they ALREADY carry Project = sre-lab (aws:ResourceTag).
  #   2. New things: create them only if the request PUTS Project = sre-lab on them (aws:RequestTag).
  #   3. The tag itself: may be written only while creating something (ec2:CreateAction), never
  #      afterwards, so nobody can relabel another project's resource as sre-lab ("tag laundering").
  # Checked in CloudTrail first: Terraform sends all tags at creation and never calls CreateTags,
  # DeleteTags or ModifyInstanceMetadataOptions, so those are gone.
  # ModifySecurityGroupRules was removed on the same evidence and ADDED BACK 2026-11-27: CloudTrail
  # had never seen it because every session was a fresh build. Changing my_ip on a live lab
  # modifies the existing rules in place -> denied. CloudTrail shows usage, not necessity.
  # No new power: Authorize + Revoke on the same tagged groups could already do the same thing.
  # The ARNs below all contain var.region, which replaces the old aws:RequestedRegion check.

  # --- 1. Existing lab things only ---
  statement {
    sid = "Ec2ChangeOnlyThingsTaggedLab"
    actions = [
      "ec2:DeleteSecurityGroup",
      "ec2:ModifySecurityGroupRules",
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupEgress",
      "ec2:DeleteKeyPair",
      "ec2:StartInstances",
      "ec2:StopInstances",
      "ec2:RebootInstances",
      "ec2:TerminateInstances",
    ]
    resources = [
      "${local.ec2_arn}:security-group/*",
      "${local.ec2_arn}:key-pair/*",
      "${local.ec2_arn}:instance/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = ["sre-lab"]
    }
  }

  # Adding or removing a rule is ALSO checked against the rule itself (security-group-rule).
  # A brand-new rule has no tags yet, so a tag check here would always fail. That's safe without one:
  # the same call is checked against the rule's security group above, which must be tagged sre-lab.
  statement {
    sid = "Ec2RulesInsideLabGroups"
    actions = [
      "ec2:ModifySecurityGroupRules",
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupEgress",
    ]
    resources = ["${local.ec2_arn}:security-group-rule/*"]
  }

  # Termination protection only. Found in CloudTrail: Terraform's destroy first sends
  # ModifyInstanceAttribute disableApiTermination=false, as a safety habit. Every other attribute
  # (instanceType, userData, ...) is refused: that request doesn't carry this condition key, so the
  # Allow doesn't match. Closes the Nov 21 hole: stop -> make it huge or change userData -> start.
  # Not strictly needed: drill 2 (Nov 23) proved Terraform ignores a denial here and terminates anyway.
  # Kept so routine destroys don't leave an UnauthorizedOperation in CloudTrail (a false alarm later).
  statement {
    sid       = "Ec2OnlyTurnOffTerminationProtectionOnLab"
    actions   = ["ec2:ModifyInstanceAttribute"]
    resources = ["${local.ec2_arn}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = ["sre-lab"]
    }
    condition {
      test     = "StringEquals"
      variable = "ec2:Attribute/DisableApiTermination"
      values   = ["false"]
    }
  }

  # --- 2. New things must be born with Project = sre-lab ---
  statement {
    sid       = "Ec2CreateOnlyIfTaggedLab"
    actions   = ["ec2:CreateSecurityGroup", "ec2:ImportKeyPair"]
    resources = ["${local.ec2_arn}:security-group/*", "${local.ec2_arn}:key-pair/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Project"
      values   = ["sre-lab"]
    }
  }

  # A new security group is also checked against the VPC it goes into (the untagged default VPC).
  statement {
    sid       = "Ec2CreateSecurityGroupInAnyVpc"
    actions   = ["ec2:CreateSecurityGroup"]
    resources = ["${local.ec2_arn}:vpc/*"]
  }

  # Launching an instance touches several things at once (the instance, its disk, its network card,
  # the subnet, security group, key pair, image). AWS checks RunInstances against EACH of them.
  # The instance: small sizes only (cost guard) and born with the lab tag.
  statement {
    sid       = "Ec2LaunchOnlySmallLabInstances"
    actions   = ["ec2:RunInstances"]
    resources = ["${local.ec2_arn}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:InstanceType"
      values   = var.allowed_instance_types
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Project"
      values   = ["sre-lab"]
    }
  }

  # The disk: born with the lab tag too (CloudTrail shows Terraform tags it at launch).
  statement {
    sid       = "Ec2LaunchLabDisk"
    actions   = ["ec2:RunInstances"]
    resources = ["${local.ec2_arn}:volume/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Project"
      values   = ["sre-lab"]
    }
  }

  # Only with the lab's own security group and key pair, not another project's.
  statement {
    sid       = "Ec2LaunchWithLabGroupAndKey"
    actions   = ["ec2:RunInstances"]
    resources = ["${local.ec2_arn}:security-group/*", "${local.ec2_arn}:key-pair/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = ["sre-lab"]
    }
  }

  # Shared things a launch needs that nobody tags: AWS's image, the default subnet, and the
  # network card, which is created during the launch and gets no tags from Terraform.
  statement {
    sid     = "Ec2LaunchNeedsTheseToo"
    actions = ["ec2:RunInstances"]
    resources = [
      "arn:aws:ec2:${var.region}::image/*",
      "${local.ec2_arn}:subnet/*",
      "${local.ec2_arn}:network-interface/*",
    ]
  }

  # --- 3. The tag lock ---
  # CreateTags only as part of creating something. No CreateTags or DeleteTags afterwards, so the
  # Project tag can't be added to a foreign resource or removed from a lab one.
  # (If level0 ever changes a tag on an existing resource, the apply will fail here: by design.)
  statement {
    sid       = "Ec2TagOnlyWhileCreating"
    actions   = ["ec2:CreateTags"]
    resources = ["${local.ec2_arn}:*/*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values = [
        "RunInstances",
        "CreateSecurityGroup",
        "ImportKeyPair",
        "AuthorizeSecurityGroupIngress",
        "AuthorizeSecurityGroupEgress",
      ]
    }
  }

  # Turns the scrambled "Encoded authorization failure message" in an EC2 AccessDenied into
  # readable JSON: which action, which resource, which statement failed. For debugging the fences.
  statement {
    sid       = "StsDecodeAccessDenied"
    actions   = ["sts:DecodeAuthorizationMessage"]
    resources = ["*"]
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
    sid     = "SsmStartSessionOnLabInstances"
    actions = ["ssm:StartSession"]
    resources = [
      "${local.ec2_arn}:instance/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "ssm:ResourceTag/Project"
      values   = ["sre-lab"]
    }
  }
  statement {
    sid     = "SsmStartSessionWithRunAsDocument"
    actions = ["ssm:StartSession"]
    resources = [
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

  #Create ECR repository with name webapp
  statement {
    sid       = "EcrCreateOnlyIfTaggedLab"
    actions   = ["ecr:CreateRepository", "ecr:TagResource"]
    resources = ["arn:aws:ecr:${var.region}:${local.account_id}:repository/webapp"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Project"
      values   = ["sre-lab"]
    }
  }
  statement {
    sid = "EcrReadWebappRepo"
    actions = [
      "ecr:DescribeRepositories",
      "ecr:ListTagsForResource"
    ]
    resources = ["arn:aws:ecr:${var.region}:${local.account_id}:repository/webapp"]
  }
  statement {
    sid = "EcrLoginToken"
    actions = [
      "ecr:GetAuthorizationToken"
    ]
    resources = ["*"] #Login token is registry-wide, it can not be scoped to a repo
  }
  statement {
    sid = "EcrPushWebapp"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage" # docker push checks the manifest first (HEAD)
    ]
    resources = ["arn:aws:ecr:${var.region}:${local.account_id}:repository/webapp"]
  }
}
