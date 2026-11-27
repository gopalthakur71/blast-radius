# Account guardrail: every new instance must say who owns it.

data "aws_iam_policy_document" "guardrails" {
  statement {
    sid       = "DenyInstancesWithoutOwner"
    effect    = "Deny"
    actions   = ["ec2:RunInstances"]
    resources = ["arn:aws:ec2:*:*:instance/*"]
    condition {
      test     = "Null"
      variable = "aws:RequestTag/Owner"
      values   = ["true"]
    }
  }
}

resource "aws_iam_policy" "guardrails" {
  name        = "account-guardrails"
  description = "Account-wide guardrails"
  policy      = data.aws_iam_policy_document.guardrails.json
}

resource "aws_iam_user_policy_attachment" "operator_guardrails" {
  user       = aws_iam_user.operator.name
  policy_arn = aws_iam_policy.guardrails.arn
}
