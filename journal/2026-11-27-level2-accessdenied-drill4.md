# Drill: AccessDenied 4 (side-effect action). Level 2, 2026-11-27

**Status: done 12:42.** 11:07-11:28, 11:39-11:59, 12:13-12:42 (breaks not counted).
**Logged in with:** laptop CLI. `gt` (gt71) for the break and the fix, `sre-lab-operator` for the ticket.

## Before the drill
- Tracker said the lab was UP from Nov 26. Checked: `aws ec2 describe-instances` (non-terminated) empty,
  `terraform state list` in level0 empty → it was destroyed. **The tracker was wrong; AWS is the truth.**
  State = Terraform's belief, `describe-*` = what really exists.
- Home IP changed (`curl.exe https://checkip.amazonaws.com` → `223.190.80.159`), updated `my_ip` (with `/32`).
  Added to the cheat sheet so I stop forgetting the command.

## Setup
Claude removed one action from the operator policy in `infra/access/operator.tf` and applied it as gt,
showing only the summary (`0 added, 1 changed`).

## Ticket: "Operator can't build the lab"
```
aws_key_pair.lab: Creation complete after 1s [id=sre-lab]
Error: revoking default IPv4 egress rule for Security Group (sg-068857cfc46a0f7a1): ...
User: arn:aws:iam::…:user/sre-lab-operator is not authorized to perform: ec2:RevokeSecurityGroupEgress
on resource: arn:aws:ec2:us-east-1:…:security-group/sg-068857cfc46a0f7a1
because no identity-based policy allows the ec2:RevokeSecurityGroupEgress action.
  with aws_security_group.web, on main.tf line 17
```

### Reading it
| Part | Value |
|---|---|
| Who | `user/sre-lab-operator` ✔ (the identity we meant) |
| Action | `ec2:RevokeSecurityGroupEgress` |
| Resource | `security-group/sg-068857cfc46a0f7a1`: the **group**, not a rule |
| Why | `no identity-based policy allows` = **implicit** deny (something missing), not explicit (drill 3) |

I first said "no pointer for implicit deny": it's the "because" part. I'd also mixed it up with explicit.

### What got built? `terraform state list`
```
data.aws_iam_instance_profile.web
data.aws_ssm_parameter.al2023
data.aws_vpc.default
aws_key_pair.lab
aws_security_group.web
```
I said 5 created. Really **2**: `data.` lines are lookups of things that already exist (same slip as Nov 26).
And the SG **is** in state even though its step failed: AWS created it, the next call failed.

### Why revoke anything? (the side effect)
`main.tf` never says "revoke". But the `aws_security_group` resource always does this:
1. `CreateSecurityGroup` → AWS quietly adds a default **allow all outbound** egress rule.
2. `RevokeSecurityGroupEgress` → Terraform **removes** that default. ← denied here
3. Later, `aws_vpc_security_group_egress_rule.all` (main.tf:41) adds the egress rule I wrote.

I first read it as "it created the egress rule": backwards. **Why does Terraform do it?** So the code is the
only source of rules. If the hidden default stayed, deleting my egress rule from code would leave outbound open,
and `plan` would never show it (Terraform doesn't track what it didn't create).

### Finding the statement
- `sid` = statement ID = the statement's name; scroll up from a line to the nearest `statement {`.
- Searching `RevokeSecurity`: `RevokeSecurityGroupEgress` was only in `Ec2RulesInsideLabGroups`, whose
  resource is `security-group-rule/*`. The error's resource is `security-group/...`: **different type**, so
  that statement can never allow it.
- `Ec2ChangeOnlyThingsTaggedLab`: Resource `security-group/*` ✔, Condition `Project = sre-lab` ✔
  (checked with `aws ec2 describe-security-groups --group-ids sg-… --query "SecurityGroups[].Tags"`: Project,
  Owner from drill 3, ManagedBy, Level), Action ✗ missing. Its sibling `RevokeSecurityGroupIngress` was there.

### Fix
Added `"ec2:RevokeSecurityGroupEgress",` to `Ec2ChangeOnlyThingsTaggedLab` (myself). Apply in `infra/access`
as gt: `0 added, 1 changed, 0 destroyed` (`aws_iam_policy.operator`). I first predicted level0 numbers for it:
**each root only touches its own resources** (access = IAM, level0 = the lab).

### Rerun: the tainted security group
Operator `plan`: **6 to add, 0 to change, 1 to destroy** (I guessed changes).
```
# aws_security_group.web is tainted, so must be replaced
-/+ resource "aws_security_group" "web" {
```
**Tainted** = create started but didn't finish cleanly, so Terraform doesn't trust it and replaces it.
1 destroy = old SG; 6 add = new SG, 2 ingress, 1 egress, instance, inventory file; key pair left alone.
Operator apply succeeded = ticket closed. `terraform plan` in `infra/access` → **No changes**.

## Mistakes
- Counted `data.` lookups as created resources (again).
- Read "revoking default egress" as "created the egress rule".
- Predicted level0 resources for an `infra/access` apply.
- Expected a failed resource to be "changed", not replaced.

## What I'd say in an interview
- "Terraform failed with AccessDenied on an action you never asked for. Why?" One resource is several API
  calls. `aws_security_group` revokes AWS's default egress so code is the only source of rules. The error's
  wording names the step; the registry docs explain it.
- "Apply failed halfway. What exists now?" `terraform state list` (minus `data.`), and the failed resource is
  tainted → replaced next time. If the run was killed rather than failing, also look in AWS for orphans.
- "A teammate fixed it by adding the action to the rules statement. Would that work?" No: that statement covers
  `security-group-rule/*`, the call was on `security-group/*`. Match the resource first.
