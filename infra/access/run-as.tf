# Session Manager preferences for the whole account (this region). AWS stores them in an SSM
# document with this exact name; the console's Session Manager > Preferences page edits the same thing.
# Created here on 2026-11-21 (it did not exist before: get-document said InvalidDocument).
#
# runAsEnabled: log people in as their OWN Linux user, not the shared ssm-user.
#   Which user? The SSMSessionRunAs tag on the IAM user (operator.tf).
#   No tag (e.g. gt71)? Then runAsDefaultUser. ec2-user exists on every Amazon Linux box.
# If the Linux user doesn't exist on the server, the session fails: run Ansible first.

resource "aws_ssm_document" "session_preferences" {
  name            = "SSM-SessionManagerRunShell"
  document_type   = "Session"
  document_format = "JSON"

  content = jsonencode({
    schemaVersion = "1.0"
    description   = "Session Manager preferences (SRE lab, managed by Terraform in infra/access)"
    sessionType   = "Standard_Stream"
    inputs = {
      runAsEnabled                = true
      runAsDefaultUser            = "ec2-user"
      idleSessionTimeout          = "20"
      s3BucketName                = ""
      s3KeyPrefix                 = ""
      s3EncryptionEnabled         = false
      cloudWatchLogGroupName      = ""
      cloudWatchEncryptionEnabled = false
      cloudWatchStreamingEnabled  = false
      kmsKeyId                    = ""
      shellProfile = {
        linux   = ""
        windows = ""
      }
    }
  })
}
