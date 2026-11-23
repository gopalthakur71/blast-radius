# Build: CloudTrail trail to S3. Level 2, 2026-11-22

**What:** turned on a permanent audit log for the whole AWS account. A CloudTrail **trail** now copies every
API call (all regions, including IAM) into an S3 bucket we own, keeps it for a year, and signs it every hour so
any edit or deletion can be proved. Built in `infra/access/cloudtrail.tf`, applied as `gt71`.
**Logged in with:** laptop CLI as `gt71`. No server today.

## Why a trail, when Event history already exists
| | Event history (always on) | Trail (built today) |
|---|---|---|
| Kept for | 90 days, fixed | as long as we choose (365 days, lifecycle rule) |
| Where | inside CloudTrail only | files in our own S3 bucket |
| Cost | free | first trail's management events free; S3 a few cents/month |
| Tamper proof | no | yes: hourly signed digest files |

A postmortem months later, or "who changed this IAM policy in March?", needs the trail.

## What Terraform built (plan: 5 to add, predicted 5)
1. `aws_s3_bucket` `sre-lab-cloudtrail-<account id>` (bucket names are global, the account ID keeps it unique)
2. `aws_s3_bucket_public_access_block`: no public access, ever
3. `aws_s3_bucket_lifecycle_configuration`: delete log files after 365 days (cost guard)
4. `aws_s3_bucket_policy`: only the CloudTrail service may write, only for **our** trail (`aws:SourceArn`)
5. `aws_cloudtrail` `sre-lab-trail`:
   - `is_multi_region_trail = true`: records every region, not just us-east-1
   - `include_global_service_events = true`: IAM/STS are global; without it, IAM changes are missed
   - `enable_log_file_validation = true`: hourly digests prove no log was edited or deleted

The `data "aws_iam_policy_document"` block is not counted: data blocks only read or build, never create.
The operator has no S3 or CloudTrail write rights, so it cannot delete the logs or switch the trail off.

## Timeline (IST)
- 13:27  branch `cloudtrail-trail`; explain-back on PassRole (see below)
- ~13:45 `aws cloudtrail describe-trails` → `trailList: []`: no trail, only Event history
- ~14:00 read `cloudtrail.tf`; predicted 4, then corrected to 5 with the trail itself; `terraform plan` → 5
- ~14:05 checked `s3_bucket_name` in the plan: `(known after apply)` (bucket doesn't exist yet), full
  name visible on the bucket resource instead
- 14:12  `terraform apply` → 5 added. Lifecycle finished **last** (59 s, S3 confirms the rule everywhere);
  order only follows dependencies (`depends_on` made the trail wait for the bucket policy)
- 14:12  `get-trail-status` → `IsLogging: true`; `LatestDeliveryAttemptTime` empty (first file not yet sent)
- 14:17  first log file in S3 (5 min after start)
- 17:13  after a break: `aws s3 ls` → 8 buckets in the account, one is the lab's
- 17:15  `aws s3 ls s3://…/ --recursive` → hourly `CloudTrail-Digest` files for every region (14:26, 15:26, 16:26);
  `…/CloudTrail/us-east-1/` → 18 event log files, including some from the break (other projects, AWS services)

## Reading the bucket layout
```
AWSLogs/<account>/CloudTrail/<region>/<yyyy>/<mm>/<dd>/<account>_CloudTrail_<region>_<yyyymmddThhmmZ>_<random>.json.gz
AWSLogs/<account>/CloudTrail-Digest/<region>/...   ← hourly signatures (log file validation)
```
- Files come in 5-minute windows (`0850Z`, `0855Z`, ...). Several with the same time = several sources.
- **No file for a window = no API calls** in it. Gaps are quiet periods, not lost data.
- Regions we never use (Tokyo `ap-northeast-1`, Seoul `ap-northeast-2`) still get digests: proof the trail watches them.

## Explain-back: PassRole privilege escalation (from Nov 21)
My answer got the **goal** right (the operator must have no hidden route to admin) but missed the mechanism,
and gave the wrong reason for moving the role (it survives destroys: a side effect, not the reason).
- **PassRole** = permission to hand a role to an AWS service ("EC2, run with role X"). The server then has X's
  powers; log in to it and you act as X. You never become admin, you **borrow** it.
- The role moved to `infra/access` because building it in `level0` needed `iam:CreateRole`, and whoever creates
  a role writes its **trust policy**. Now gt71 builds it once; the operator may only PassRole that one role to EC2.
- Check question: PassRole on `Resource: "*"` → admin? **Yes**: any powerful role already in the account that
  trusts EC2 could be put on a new server.
- Never seen in the console because as admin it always passed. It is checked silently in the "IAM instance
  profile" dropdown (EC2), "Execution role" (Lambda), ECS task roles, CodeBuild roles.

## Deferred to the next session with a server up
- `SSMSessionRunAs` tag on gt71 + a matching Linux user (Ansible). The tag alone does nothing; needs a login to prove.
- Open one log file and find my own `StartSession` event in it.

## What I'd say in an interview
- "How do you know who did what in AWS?" CloudTrail; Event history for 90 days, a trail to S3 for longer.
- "How would you know if someone deleted the audit logs?" Log file validation (`aws cloudtrail validate-logs`).
- "Why multi-region?" An attacker with a stolen key launches miners in a region you never look at.
- "Why is `iam:PassRole` on `*` dangerous?" It lets you put any existing powerful role on a server you control.
