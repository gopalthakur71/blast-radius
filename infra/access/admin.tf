# The admin IAM user (gt71). Created by hand in the console on 2025-05-22, long before this repo,
# so no code described it. Brought into Terraform with `terraform import` on 2026-11-30 so that
# its tags (and soon its SSM Run As tag) are in code and reviewed in a PR, not set by hand (drift).
#
# This is the break-glass account: the only user that can fix IAM if something goes wrong.
# prevent_destroy makes Terraform refuse any plan that would delete it, e.g. a careless
# `terraform destroy` in this folder. To really remove it, delete this block on purpose first.
resource "aws_iam_user" "admin" {
  name = "gt71"

  # tags is the COMPLETE list: any tag on the real user that is missing here gets removed.
  # admin_private_tags holds the access-key description tag (its key is the access key ID),
  # which stays out of the repo: the value lives in the git-ignored terraform.tfvars.
  tags = merge(
    { gopal = "ijor", SSMSessionRunAs = "gt71"  },
    var.admin_private_tags,
  )

  lifecycle {
    prevent_destroy = true
  }
}
