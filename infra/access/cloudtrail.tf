# CloudTrail trail: a permanent copy of every AWS API call in this account, kept in S3.
# Event history (free, always on) keeps only 90 days; this keeps a year, for postmortems and "who did what".
# Lives in infra/access (applied as gt71): the operator has no S3 or CloudTrail write rights, so it
# cannot delete the logs or switch the trail off.

locals {
  trail_name = "sre-lab-trail"
  trail_arn  = "arn:aws:cloudtrail:${var.region}:${local.account_id}:trail/${local.trail_name}"
  log_bucket = "sre-lab-cloudtrail-${local.account_id}" # bucket names are global, account ID keeps it unique
  log_days   = 365
}

# ------------------------------------------------------------ the bucket -----
resource "aws_s3_bucket" "trail_logs" {
  bucket = local.log_bucket
}

# No public access, ever.
resource "aws_s3_bucket_public_access_block" "trail_logs" {
  bucket                  = aws_s3_bucket.trail_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Cost guard: delete log files after a year.
resource "aws_s3_bucket_lifecycle_configuration" "trail_logs" {
  bucket = aws_s3_bucket.trail_logs.id

  rule {
    id     = "expire-old-logs"
    status = "Enabled"
    filter {}

    expiration {
      days = local.log_days
    }
  }
}

# Who may write into the bucket: only the CloudTrail service, and only for OUR trail.
data "aws_iam_policy_document" "trail_logs" {
  # CloudTrail checks the bucket's ACL before it starts writing.
  statement {
    sid = "CloudTrailAclCheck"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.trail_logs.arn]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  # CloudTrail writes log files under AWSLogs/<account id>/.
  statement {
    sid = "CloudTrailWrite"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.trail_logs.arn}/AWSLogs/${local.account_id}/*"]
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }
}

resource "aws_s3_bucket_policy" "trail_logs" {
  bucket = aws_s3_bucket.trail_logs.id
  policy = data.aws_iam_policy_document.trail_logs.json
}

# ------------------------------------------------------------- the trail -----
resource "aws_cloudtrail" "lab" {
  name           = local.trail_name
  s3_bucket_name = aws_s3_bucket.trail_logs.id

  is_multi_region_trail         = true # record calls in every region, not just us-east-1
  include_global_service_events = true # IAM and STS are "global": without this, IAM changes are missed
  enable_log_file_validation    = true # hourly signed digest files: proves no log was edited or deleted

  # The bucket policy must exist first, or CloudTrail refuses: "insufficient permissions to access S3 bucket".
  depends_on = [aws_s3_bucket_policy.trail_logs]
}
