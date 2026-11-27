# Build + break: ABAC tag fences on the operator. Level 2, 2026-11-23

**What:** closed two holes in `sre-lab-operator`'s policy (`infra/access/operator.tf`), both found by the Nov 21
security review:
1. EC2 write actions ran on `Resource "*"` with only a region check, so the operator could change **any**
   security group or instance in us-east-1, not just the lab's.
2. `ec2:ModifyInstanceAttribute` was fully open: stop the instance, make it huge (skips the `RunInstances` size
   guard) or swap its `userData`, then start it.

The fix uses **ABAC** (attribute-based access control): allow a write only if the tags say it's lab.
**Logged in with:** laptop CLI, `gt71` for the policy and the test target, `--profile sre-lab-operator` for every attack.

## RBAC, resource-based, ABAC: three different things
| Idea | Question it answers | In this lab |
|---|---|---|
| RBAC (**role**-based) | What may this *job* do? | `sre-lab-operators` group + its policy |
| Resource-based policy | Who may touch *this thing*? Sits on the resource | CloudTrail bucket policy, role trust policies. **EC2 has none** |
| ABAC (attribute-based) | Do the *tags* match? | today: `Project = sre-lab` |

EC2 has no resource-based policies and lab IDs change on every apply, so tags are the only fence that works.
ABAC doesn't replace RBAC: the tag condition sits *inside* the group's policy.
Tags can be read in three places: on the resource (`aws:ResourceTag/...`), in the request (`aws:RequestTag/...`,
tags being put on something new), on the caller (`aws:PrincipalTag/...`; `SSMSessionRunAs` is one).

## Proving the hole first (before the fix)
- gt71 made a throwaway security group `not-the-lab`, tagged `Project = other` (free).
- Operator: `authorize-security-group-ingress ... --port 22 --cidr 203.0.113.0/24` → `"Return": true`.
  The lab user opened SSH on "another project's" firewall. (203.0.113.0/24 is a documentation range: opens nothing real.)
- Prediction: right (allowed), from `resources = ["*"]` + a region-only condition.

## Tag laundering: why a tag check alone isn't enough
With only "allowed if `Project = sre-lab`" added, the operator still had `ec2:CreateTags` on `*`:
1. add rule to `not-the-lab` → denied (tag is `other`)
2. `create-tags Project=sre-lab` on it → allowed (no fence on tagging)
3. add rule again → allowed (the tag now says lab)

The tag is the key; the operator could cut their own key. **Who may change the tag matters as much as the tag check.**

## Evidence before removing a permission (CloudTrail)
I wanted to delete `ModifyInstanceAttribute`. First checked who uses it:
`lookup-events ... EventName=ModifyInstanceAttribute` → 5 calls (Nov 20 gt71, Nov 21 operator), all at **destroy** time.
I predicted **empty**: wrong. The event showed:
```
"userAgent": "... Terraform/1.15.2 ... terraform-provider-aws/5.100.0 ..."
"requestParameters": {"instanceId": "i-05ac...", "disableApiTermination": {"value": false}}
```
Terraform turns termination protection off before every terminate (a safety habit). At the time we concluded that
deleting the permission would break every destroy. **Corrected later the same day (drill 2): that was wrong.**
Terraform ignores a denial on this call and terminates anyway. CloudTrail shows **usage, not necessity**. We kept
the narrow Allow anyway, so routine destroys don't leave an `UnauthorizedOperation` in CloudTrail (see drill 2).
Also checked: Terraform puts all tags on **at creation** (`tagSpecificationSet` on the security group, key pair,
instance + disk, rules) and never calls `CreateTags`, `DeleteTags`, `ModifySecurityGroupRules` or
`ModifyInstanceMetadataOptions`, so those four could go.

## The fix (3 parts + the attribute fence)
1. **Existing things:** delete / rules / start / stop / terminate only if `aws:ResourceTag/Project = sre-lab`.
2. **New things:** create a security group, key pair, instance or disk only if `aws:RequestTag/Project = sre-lab`.
   A launch may use only the lab's own security group and key pair.
3. **Tag lock:** `CreateTags` only with `ec2:CreateAction` (tagging while creating). `DeleteTags` gone.
4. **`ModifyInstanceAttribute`:** lab instance **and** `ec2:Attribute/DisableApiTermination = false`. A resize
   request doesn't carry that key, so the Allow doesn't match. (Key found in community sources, not an official
   AWS example: our own test is what proved it.)
5. Added `sts:DecodeAuthorizationMessage` for debugging denials.

`terraform plan` in `infra/access`: **0 add, 1 change, 0 destroy** (predicted 1 change). The one resource is
`aws_iam_policy.operator`; the statements are just its text.

## Proof after the fix
| Time (IST) | As operator | Result |
|---|---|---|
| ~13:10 | add rule (port 23) to `not-the-lab` | `UnauthorizedOperation` (predicted) |
| ~13:15 | `create-tags Project=sre-lab` on it (laundering) | `UnauthorizedOperation` (predicted denied) |
| ~13:25 | level0 apply | 7 added (predicted 7) |
| 13:29 | `modify-instance-attribute --instance-type Value=t3.2xlarge` on the **lab** instance | `UnauthorizedOperation` (predicted) |
| 13:30 | level0 destroy (Terraform sends `disableApiTermination=false`) | 7 destroyed; CloudTrail shows it **allowed** (would have destroyed even if denied: see drill 2) |
| ~13:32 | delete `not-the-lab` | operator denied (predicted); gt71 `Return: true` |

The two 13:29 / 13:30 CloudTrail rows are the cleanest proof: same user, same action, same instance, only the
attribute differs, and the policy told them apart.

Trick: AWS checks permission **before** state, so the resize test didn't need a stopped instance.
`IncorrectInstanceState` would have meant "permission passed" (hole open); `UnauthorizedOperation` = fenced.

## Reading a denial
- `because no identity-based policy allows` = **implicit** deny (missing yes). Fix: add or widen an Allow.
- `with an explicit deny in ...` = **explicit** deny (a written no). Always wins, even over admin. Adding Allows never helps.
- Decoded message (`aws sts decode-authorization-message`): `"explicitDeny": false`, `matchedStatements: []`, and
  `context.conditions` = every key AWS had. For the laundering attempt `ec2:CreateAction` was **missing**: that's why.
- Finding the statement: search the policy for the **action** name first (the verb), not the target (the noun).

## Side finding: WSL `git status` showed 22 files
Windows Git has `core.autocrlf = true` (repo LF, disk CRLF, converted on add). WSL Git doesn't, so every `\r` looks
like a change in files `.gitattributes` doesn't pin (`.md`, `.timer`, `.log`, `.lock.hcl`). I'd staged them in WSL;
`git reset` there unstaged without touching the files. **Git from PowerShell only.** Parked: `*.timer text eol=lf`
(`healthcheck.timer` runs on Linux).

Also: `git branch -d` refused to delete `cloudtrail-trail` because PR #7 was still **open**, not merged.
`git diff main <branch> --stat` showed 6 files of difference. Empty diff = safe to `-D`.

## What I got wrong
- Predicted CloudTrail would show no `ModifyInstanceAttribute` calls (Terraform uses it at destroy).
- Named a `sid`, then line 86 (`resources = [...]`, AWS resources in the policy text), as the plan's resource.
  "Resource" means two things: ARNs inside a policy vs Terraform `resource` blocks that `plan` counts.
- Twice picked the wrong statement as the decider (right outcome both times). Method: search for the action.
- Read `explicitDeny` in the decoded JSON and missed its value `false`. Read pairs, not words.
  Again in drill 1: said `matchedStatements` was not empty; it was `[]`.
- Drill 1 rerun: predicted 1 change + 6 add, got 3 add (partial apply, separate state).
- (Claude) Concluded from CloudTrail that destroy needs `ModifyInstanceAttribute`; drill 2 proved it doesn't.
  Also overstated the decoder ("every key AWS had").

## AccessDenied drills (afternoon, 15:24-15:58 + 16:05-16:12)
Claude broke one thing in the operator policy and applied it as gt71. I worked only from the error (no `git diff`).
Good policy backed up first and restored at the end (`plan`/`apply` as gt71).

**Drill 1: resource pattern. Solved.**
- Ticket: operator `terraform apply` on level0 fails. Error: `ec2:ImportKeyPair` on `…:key-pair/sre-lab`,
  `no identity-based policy allows` → implicit. Decoded: `explicitDeny: false`, `matchedStatements: []`.
- Searched the policy for `ImportKeyPair` → `Ec2CreateOnlyIfTaggedLab`. Action ✔. Resource: `keypair/*` vs
  `key-pair/sre-lab` ✘. `*` only covers the text where it sits. Fixed line 136, plan `1 change` (predicted).
- Claude's hints ("look at the word before the `/`") nearly gave it away: fewer hints next time.
- Rerun of level0 apply: I predicted 1 change + 6 add; it was **3 add**. The failed apply had already built the
  security group + 3 rules (no rollback, kept in state); the key pair, instance and inventory were left. And the
  "1 change" was the policy, which lives in `infra/access`, a different state: level0 never sees it.
- The decoder did NOT list `aws:RequestTag/Project`, though Terraform sends it (the same apply passed at 13:25).
  The decoded context isn't a complete list of keys.

**Drill 2: condition. The break was invisible.**
- Break: in `Ec2OnlyTurnOffTerminationProtectionOnLab`, `"false"` → `"False"` (StringEquals is case-sensitive).
- Ticket: operator `terraform destroy` fails. But it **didn't**: `Destroy complete! Resources: 7 destroyed.`
- Two hypotheses, settled with CloudTrail (the event appeared ~5 min later):
  ```
  10:36:43Z ModifyInstanceAttribute disableApiTermination=false → Client.UnauthorizedOperation
  10:36:43Z TerminateInstances                                  → allowed
  ```
  The break worked (denied), but **Terraform ignored the denial** and terminated in the same second. No error, no
  warning on screen. A **silent failure**: everything green, the only trace is in the audit log.
- Consequence: this morning's claim ("removing it breaks every destroy") was wrong; corrected above.
- Decision: keep the narrow Allow. Removing it is also safe, but leaves an `UnauthorizedOperation` in CloudTrail on
  every destroy, which would be a false alarm once we alert on denied calls (Level 3).

Drills 3 (explicit deny) and 4 (side-effect action) not done: next session.

## Still open
- `ssm:StartSession` is still on `instance/*` with no tag check: the operator could open a shell on any
  instance in us-east-1 that runs the SSM agent. Same ABAC fix (`ssm:resourceTag/Project`), needs a server to
  test → next server session, with the gt71 `SSMSessionRunAs` tag.

## What I'd say in an interview
- "How do you scope IAM when resource IDs change every deploy?" ABAC: tag fence on existing resources
  (`aws:ResourceTag`), require the tag on create (`aws:RequestTag`), and lock tagging to creation time
  (`ec2:CreateAction`) so nobody can relabel their way in.
- "How do you remove a permission safely?" CloudTrail first, to see who calls it. But calls ≠ needs: I thought
  Terraform's destroy needed `ModifyInstanceAttribute`, then a test showed it ignores the denial. Check usage, then test.
- "Ever seen a silent failure?" `terraform destroy` said complete while one call was denied. Only CloudTrail's
  `errorCode` showed it.
- "Implicit vs explicit deny?" Missing Allow vs written Deny; explicit always wins, and the error text tells you which.
