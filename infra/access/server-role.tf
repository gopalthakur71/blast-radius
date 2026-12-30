# The role the lab server wears. Moved here from infra/level0 on 2026-11-21 (security review finding).
#
# Why here and not in level0: if the operator could create roles, it could create one that trusts
# ITSELF instead of EC2 and switch into it. Now only the admin (gt71) creates roles, once, and the
# operator may only hand this one role to EC2 (iam:PassRole in operator.tf).
# The best fence is not handing out the power at all.
#
# Permanent and free (IAM costs nothing), so it survives every level0 destroy.

resource "aws_iam_role" "web" {
  name = "sre-lab-web"

  # Trust policy: WHO may use this role. Only EC2 instances, nobody else.
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# WHAT the role may do: be a Session Manager target (the "server side" of the phone call).
resource "aws_iam_role_policy_attachment" "web_ssm" {
  role       = aws_iam_role.web.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# The holder that lets an EC2 instance carry the role. level0 looks it up by name.
resource "aws_iam_instance_profile" "web" {
  name = "sre-lab-web"
  role = aws_iam_role.web.name
}

# WHAT the server may do in ECR: pull the lab image. Never push (CI pushes, servers pull).
data "aws_iam_policy_document" "web_ecr_pull" {
  statement {
    sid       = "EcrLoginToken"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid = "WebEcrPull"
    actions = [
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer"
    ]
    resources = ["arn:aws:ecr:${var.region}:${local.account_id}:repository/webapp"]
  }
}

# Attaches the document above to the role as an inline policy.
resource "aws_iam_role_policy" "web_ecr_pull" {
  name   = "sre-lab-web-ecr-pull"
  role   = aws_iam_role.web.id
  policy = data.aws_iam_policy_document.web_ecr_pull.json
}
