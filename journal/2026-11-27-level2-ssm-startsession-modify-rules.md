# Tag-fenced StartSession + a real AccessDenied on a live IP change. Level 2, 2026-11-27

**Status: done 17:58, lab destroyed as the operator.** 16:33-17:58 (85 min). Branch `ssm-session-scope`, uncommitted.
**Logged in with:** laptop CLI. `gt` for `infra/access`, `sre-lab-operator` for level0 and SSM.

## 1. Fence `ssm:StartSession` (planned)
Before: `SsmStartSession` allowed `instance/*`: the operator could open a shell on **any** instance in the account.
- `StartSession` is checked against **two** resources: the instance and the Run As document.
- My prediction: a tag condition on the old statement → login denied, because the document has no tag. ✔
- Fix (written by me, 2nd try; first try copy-pasted two identical statements):
  - `SsmStartSessionOnLabInstances`: `instance/*` + condition `ssm:resourceTag/Project = sre-lab`
  - `SsmStartSessionWithRunAsDocument`: the document only, no condition (its name already fences it)
- Applied as gt: 0/1/0 (predicted). Proved: `aws ssm start-session --target i-… --profile sre-lab-operator` →
  `whoami` = `sre-lab-operator`, session ID starts `sre-lab-operator-`.
- **Still to prove:** an untagged instance is refused.

## 2. Incident: operator can't apply a new IP (unplanned)
- Ansible: `UNREACHABLE … port 22: Connection timed out`. My guess: IP changed ✔ (timeout = SG drops silently).
- I edited `terraform.tfvars` but didn't apply → AWS still had the old IP. **tfvars is just a file until apply.**
- Operator apply:
  ```
  aws_vpc_security_group_ingress_rule.ssh: Modifying... [id=sgr-…]
  not authorized to perform: ec2:ModifySecurityGroupRules on resource: …:security-group/sg-…
  because no identity-based policy allows …
  ```
  Pointers that it's a change, not a create: the action name, "updating" in the error, `~` in the plan, the
  progress line already has an ID. `state list` didn't help (all 7 existed; nothing tainted).
- **Root cause:** on Nov 23 we removed `ModifySecurityGroupRules` because CloudTrail never showed Terraform
  calling it. Every session was a fresh build, and new rules are created with the current IP, never modified.
  First live IP change = first time it's needed. **CloudTrail shows usage, not necessity** (drill 2, now for real).
- **Decision: A (add it back), not B (destroy + apply on every IP change).** My reason: it adds no new power;
  Authorize + Revoke on the same tagged groups could already do the same thing. Also: IP changes most sessions,
  so B is toil.
- First try: missing `ec2:` prefix (would make AWS reject the whole policy).
- Added to `Ec2ChangeOnlyThingsTaggedLab` → applied → error **moved**: now on `security-group-rule/sgr-…`.
  The group check passed; the rule is checked too. Added to `Ec2RulesInsideLabGroups` as well.
  No breach without a tag condition there: every rule call is also checked against its group, which is fenced.
- Apply complete, but rules came out `.90` while my laptop was `.92`: tfvars still had the wrong value.
  **"Apply complete" = did what the file said, not that the file was right.** Fixed, applied, Ansible
  `changed=17 failed=0`.
- Comment in `operator.tf` updated so nobody removes it again for the same reason.

## Mistakes
- Edited tfvars, didn't apply, ran Ansible. Then applied a wrong IP (`.90` vs `.92`).
- Missed `ec2:` on the action; copy-pasted two identical statements.
- Mixed up Nov 21 (role moved), Nov 23 (ABAC), Nov 26 (Owner tag).
- Thought `-out` skips the `yes` (it's `-auto-approve`; `-out` saves a plan file to apply later).

## What I'd say in an interview
- "You removed a permission using CloudTrail, and it broke something weeks later. What happened?" CloudTrail
  only shows calls that happened. Our sessions never modified a rule in place, so the evidence was incomplete.
  Now I test the paths I haven't exercised, or keep the permission when it adds no new power.
- "How do you decide if a new permission is safe?" Same resources, same fence, and compare with what's already
  allowed: Modify = Revoke + Authorize, so no new power.
