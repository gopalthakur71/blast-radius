# Build: least-privilege lab user + SSM Run As. Level 2 (start), 2026-11-21

**What:** stopped doing daily lab work as an admin. New permanent Terraform root `infra/access` (run as `gt71`)
creates a non-admin IAM user `sre-lab-operator` that can build and destroy `infra/level0`, open Session Manager,
and read CloudTrail, and nothing else. Session Manager now logs that user in as its **own Linux user**
(Run As), so the server's sudo log names the person instead of the shared `ssm-user`.
**Logged in with:** laptop CLI as `gt71`, then as `sre-lab-operator` (`--profile`); SSM on the server.

## Where gt71's power comes from (traced by hand)
```
aws sts get-caller-identity                              → user/gt71
aws iam list-attached-user-policies --user-name gt71     → only IAMUserChangePassword
aws iam list-groups-for-user --user-name gt71            → group Admin
aws iam list-attached-group-policies --group-name Admin  → AdministratorAccess
aws iam get-policy-version --policy-arn ...AdministratorAccess --version-id v1
```
`AdministratorAccess` is one statement: `Effect: Allow`, `Action: *`, `Resource: *`. Short because it isn't specific.
Power can come from: a directly attached policy, a **group**, or an **inline** policy.

## The danger: privilege escalation through PassRole
A "non-admin" who may (1) create roles, (2) attach any policy, (3) pass roles to EC2 can make an admin role,
launch a server wearing it, log in and act as admin. Nobody gave them admin; they **reached** it.
First design: three fences (role names `sre-lab-*`, attach only `AmazonSSMManagedInstanceCore`, PassRole only to
EC2), and deliberately **no `iam:PutRolePolicy`** (an inline policy has no ARN, so the attach fence never sees it).
An automated security review then found a hole: `CreateRole` also writes the **trust policy**, so the operator
could make a role that trusts *itself* and switch into it. Final design: the admin creates the server role once
(`infra/access/server-role.tf`); the operator can only **read** it and **pass it to EC2**. Removing a power beats fencing it.

## Proved, as `sre-lab-operator`
| Test | Result |
|---|---|
| `aws iam list-users` | AccessDenied (`iam:ListUsers` not in the policy) |
| `attach-role-policy ... AdministratorAccess` | AccessDenied, **although `iam:AttachRolePolicy` was in the policy**: the Condition (policy ARN) didn't match |
| `create-role sre-lab-test` (after the fix) | AccessDenied. 40 minutes earlier this would have worked |
| `terraform destroy` in level0 | 7 destroyed |
| `terraform apply` in level0 | 7 added (RunInstances passed the instance-type guard + PassRole) |
| SSM as `gt71` | `whoami` → `ec2-user` (no `SSMSessionRunAs` tag → `runAsDefaultUser`) |
| SSM as operator | `whoami` → `sre-lab-operator`; SessionId `sre-lab-operator-...`; sudo log: `sre-lab-operator : ... USER=root ; COMMAND=/usr/bin/journalctl` |

## Timeline (IST)
- 13:54  Started. `git pull` (fast-forward PR #4 + #5), branch `lab-access-hardening`
- 13:56-14:58  Traced gt71 → Admin → AdministratorAccess; identities (root, IAM user, role); mapped level0 resources to services; PassRole escalation. Breaks 14:05-14:07 and 14:58-16:23 (nap) not counted
- 16:2x  `terraform init` + `plan` (5 to add, predicted) + `apply` in `infra/access`
- 16:3x  Traced the new chain the same way; access key by CLI (not Terraform: the secret would sit in state), profile `sre-lab-operator`; AccessDenied tests
- 16:5x  Gap #2 fix: role moved to `infra/access`, level0 looks it up (`data "aws_iam_instance_profile"`). Plan 3 add 1 change (right)
- 17:0x  level0 applied as `gt71` by mistake (forgot `-var`), so destroyed + re-applied as operator. New server = new IP + instance ID
- 17:3x  Ansible: forgot `-i inventory.ini` → empty PLAY RECAP ("no hosts matched"). With it: `changed=17` (predicted). 5-min call not counted
- 17:4x  `infra/access` apply: Run As document + user tag (1 add, 1 change). First SSM test landed as `ec2-user`: `describe-sessions` showed `Owner: user/gt71` (profile missing). Retried with `--profile` → `sre-lab-operator`
- 17:58  Also checked as gt71: lands as `ec2-user`, sudo log shows `ec2-user` (same name Ansible uses → give gt71 its own Run As tag later)
- 18:02  Destroyed as operator (7). Done, 156 min

## Gotchas
- `Effect` is only ever `Allow` or `Deny`, never `*`.
- An **empty PLAY RECAP** means nothing ran, not "all OK".
- "Not found" has a different name per service: IAM `NoSuchEntity`, SSM `InvalidDocument`, S3 `NoSuchBucket`.
- IAM checks **permission before existence**: the operator got AccessDenied for a role that didn't exist.
- Read the apply's **Outputs** every time: a new server means a new IP and instance ID (`terraform output`).
- Close SSM sessions with `exit`: sessions from Nov 19-20 were still listed as `Connected`.

## Still open (this branch)
- Gap #1: EC2 instance actions and StartSession aren't limited to `Project = sre-lab` tagged resources (ABAC).
- CloudTrail trail to S3.
- IAM AccessDenied drills (README).

## Interview version (to polish)
"I replaced daily admin use with a least-privilege operator user managed in Terraform. The interesting part was
PassRole: a user who can create roles and pass them to EC2 can escalate to admin. I first fenced it with name and
policy-ARN conditions; a review showed CreateRole also controls the trust policy, so I moved role creation to an
admin-only Terraform root and left the operator only PassRole on one role, to EC2. I proved it with AccessDenied
tests and a full apply/destroy as the operator, and added SSM Run As so server logs show who ran sudo."
