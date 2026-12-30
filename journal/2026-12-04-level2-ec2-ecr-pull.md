# Level 2, 2026-12-04 — Pulling webapp from ECR on EC2

**Result** — Docker pulled `webapp:90ff4f8` on the lab server. The digest
matched the [December 3 push](2026-12-03-level2-ecr-push-least-privilege.md).
We stopped before starting the container.

## Getting onto the server

The SSM session started but never gave me a shell. I checked the Run As tag
on gt71. It named a Linux user that Ansible had yet to create. I corrected
the stale fallback comment in `infra/access/run-as.tf`.

My laptop's IP had changed. Updating `my_ip` changed two ingress rules
(SSH and the app). Ansible reported 23 ok and 19 changed. I connected as
the operator and installed and started Docker.

## Which identity needs permission?

At launch, AWS checks whether the operator can pass the role to EC2
(`iam:PassRole`). The instance profile holds the role. On the server,
the AWS CLI uses temporary credentials for that role to get an ECR token.
The assumed role in the denial told me where to fix the policy.

| Step | Permission added to the server role | Scope |
|---|---|---|
| Authenticate | `ecr:GetAuthorizationToken` | `*` |
| Read the manifest | `ecr:BatchGetImage` | `webapp` |
| Download layers | `ecr:GetDownloadUrlForLayer` | `webapp` |

## Two failures that looked different

- IAM rejected the policy with `MalformedPolicyDocument`. I removed the
  underscores from the statement ID.
- The layer download was still denied immediately after apply. I checked
  `get-role-policy` and saw the permission already attached. The retry
  succeeded without another policy change, consistent with IAM propagation.

## Next check

Check which process owns port 8000 before publishing a container port.
Request `/` and compare the response's `host` with the container ID so
the original systemd service can't give us a false positive.
