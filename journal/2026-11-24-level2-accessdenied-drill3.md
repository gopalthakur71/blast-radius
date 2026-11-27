# Drill: AccessDenied 3 (explicit deny). Level 2, 2026-11-24

**Status: drill 3 done 2026-11-26 16:25. Lab is UP (instance running).** Part 1 Nov 24 12:21-12:59 (38 min); part 2 Nov 26 12:51-13:30 (39 min); part 3 Nov 26 15:08-16:25 (77 min).
**Logged in with:** laptop CLI. `gt` (gt71) for the break, `sre-lab-operator` for the ticket.

## Setup
Claude wrote the break into `infra/access`. Auto mode blocked Claude's admin `terraform apply` on live IAM,
so I applied it myself without seeing the plan:
```powershell
$env:AWS_PROFILE="gt"; terraform apply -auto-approve | Out-Null; $env:AWS_PROFILE="sre-lab-operator"
```
- `| Out-Null` = PowerShell's `> /dev/null`: throws stdout away. Errors (stderr) still show, so silence = success.
- Hiding output from a teammate is only OK in a **game day** (a fault injected in secret, revealed afterwards),
  for noisy scheduled jobs, or to keep secrets off screen. Otherwise save it instead: `> apply.log`.
  Discarded output = no record of what changed.

## Ticket: "The operator can't bring the lab up"
### Detour: the apply worked. Twice. Because it wasn't the operator.
1. First apply: 7 added, no error. `get-caller-identity` → **gt71**. `$env:AWS_PROFILE` = `gt`.
   The quiet command ran in another window; `$env:` only lives in one window, and new windows start as `gt`.
   Destroyed (7, predicted).
2. Switched to the operator, `get-caller-identity` → `user/sre-lab-operator`. Apply: **7 added again**.
   Claude checked CloudTrail:
   ```
   12:30:48  RunInstances  gt71
   12:35:28  RunInstances  gt71   ← the run "as the operator"
   ```
   Cause: `infra/level0/terraform.tfvars` line 6 `aws_profile = "gt"`, used by the provider (`versions.tf`).
   A profile in Terraform's config beats `$env:AWS_PROFILE`. Same trap as Nov 21 (forgot `-var`).
   **`get-caller-identity` tells you who the CLI is, not who Terraform is. CloudTrail shows who really called.**
3. Destroyed as gt, then `terraform apply -var aws_profile=sre-lab-operator`.

### The error
```
UnauthorizedOperation: User: arn:aws:iam::…:user/sre-lab-operator is not authorized to perform:
ec2:RunInstances on resource: arn:aws:ec2:us-east-1:…:instance/* with an explicit deny in an
identity-based policy: arn:aws:iam::…:policy/account-guardrails.
  with aws_instance.web, on main.tf line 66
```
My reading, corrected:
| Part | I said | Sharper |
|---|---|---|
| Who | operator | ✔ `user/sre-lab-operator` |
| Action | "creating EC2" | `ec2:RunInstances`: the exact string to search policies for |
| Resource | EC2 | `…:instance/*`: the instance itself (a launch also touches disk, NIC, SG, key pair) |
| Why | whole sentence | the key words: **`with an explicit deny`** |
| Where | the instance ARN | the **policy** `account-guardrails`. The ARN is what's acted on, not where the rule lives |

- Drills 1 and 2 were **implicit** (`no identity-based policy allows`); this one is **explicit** (someone wrote a Deny).
- Would a new Allow for `ec2:RunInstances` fix it? **No**: an explicit Deny beats any Allow. (Interview add-on:
  so the fix is to change/remove the Deny, or make the request stop matching its condition.)
- The error itself named the policy ARN this time. (EC2 errors don't always; then trace user → groups → policies.)

### State of the lab right now
The failed apply was **partial** (as in drill 1): whatever Terraform built before `RunInstances` is in level0 state;
the instance is not. Check with `terraform state list` in `infra/level0` before the next apply.

## Next (part 1 plan, done in part 2 below)
1. Read the policy: `aws iam get-policy-version` from the Nov 21 journal (lines 12-15). Questions to answer
   first: which profile can read IAM? Which version is a brand-new policy on?
2. Work out which statement and which part of it matches the launch. Decide the fix, and defend it.
3. Rerun the operator apply (`-var aws_profile=sre-lab-operator`), then `terraform plan` in `infra/access`.
4. Drill 4 (side effect), destroy, PR.

## Mistakes
- Applied as gt71 twice: profile set in a different window, then tfvars overriding the env var.
- Read the action as "creating EC2" and the denial's location as the resource ARN.
- Couldn't recall the implicit-deny wording; found it in my own journal (Nov 23, drill 1).

## What I'd say in an interview
- "How do you know which identity your tool is using?" Each tool has its own config. `get-caller-identity`
  checks the CLI only; Terraform's provider `profile` won. CloudTrail `userIdentity` is the proof.
- "Implicit vs explicit deny, and why does it matter for the fix?" Implicit: find the Allow that should have
  matched. Explicit: no Allow can help; find the Deny.

## Part 2 (2026-11-26, 12:51-13:30)
### Who can read IAM? Checked, not guessed
```powershell
aws iam list-policies --scope Local --profile sre-lab-operator
```
→ `AccessDenied ... no identity-based policy allows the iam:ListPolicies action` = **implicit** deny.
Same command with `--profile gt` worked: `account-guardrails`, `DefaultVersionId: v1` (a new policy starts at `v1`).

**Is "the operator can't read its own guardrail" a bug?** No, intended (least privilege), but a trade-off:
- Reading ≠ changing. `iam:GetPolicy*` can't edit anything; I first thought "can read = guardrail is open". Wrong.
- Against: leaked keys + IAM read = an attacker maps what's fenced (reconnaissance).
- For: engineers debug their own AccessDenied. Many teams grant read-only IAM (`IAMReadOnlyAccess`).
- If wanted: one statement in `infra/access/operator.tf`, `iam:GetPolicy` / `GetPolicyVersion` / `ListPolicyVersions`
  on the one guardrail ARN only.

**"How would you let the operator modify the guardrail?"** You don't. A guardrail must never be editable by the
identity it controls. `iam:CreatePolicyVersion` on a policy attached to yourself = write `Allow *` → admin
(privilege escalation, same family as PassRole). Changes go through an admin, as a reviewed PR.

### The policy
```powershell
aws iam get-policy-version --policy-arn arn:aws:iam::<account>:policy/account-guardrails --version-id v1 --profile gt
```
```json
{ "Sid": "DenyInstancesWithoutOwner", "Effect": "Deny", "Action": "ec2:RunInstances",
  "Resource": "arn:aws:ec2:*:*:instance/*",
  "Condition": { "Null": { "aws:RequestTag/Owner": "true" } } }
```
- A statement is the whole `{ }` block. AWS prints keys alphabetically; order means nothing.
- `Null` = "is this key missing?" `"true"` → the condition is true when the request has **no** `Owner` tag.
  The value is never checked: `Owner=anything` counts as present.

| Request has `Owner` tag? | Condition | This statement |
|---|---|---|
| No | true | **Deny** (explicit, nothing overrides) |
| Yes, any value | false | steps aside; the operator's normal Allow (Nov 23 ABAC) decides |

Why the launch matched: `default_tags` in `infra/level0/versions.tf` send `Project`, not `Owner`.

### The fix (decided, not applied)
- I chose "add the tag". Right. But I put it in `operator.tf` / `guardrails.tf` and said the admin does it. Wrong:
  those files are the **rules**. `operator.tf` is the Allow side (can't beat an explicit Deny);
  `guardrails.tf` is the Deny (editing it = loosening a legit rule).
- Right: the **request** must comply. Add `Owner = "..."` to `default_tags` in `infra/level0/versions.tf`.
  The **operator** does it; no IAM change. That's the point of a guardrail: users follow it, admins aren't needed.

### Lab state at the break
`terraform state list` in `infra/level0`: 3 data sources (lookups, nothing created) + key pair, security group,
3 SG rules. No instance. Nothing here costs money, so it's fine to leave over the break.

## Next (part 2 plan, done in part 3 below)
1. Predict the plan count for the operator apply with the `Owner` tag added, then add it in `versions.tf`.
2. `terraform apply -var aws_profile=sre-lab-operator` → instance up. Check `Owner` on it.
3. `terraform plan` in `infra/access` (as gt).
4. Drill 4 (side-effect action), destroy, PR #8 (Nov 23 + this drill).

## Mistakes (part 2)
- "Can read the guardrail" = "guardrail is open" (read vs write).
- Fix in the rule files, by the admin, instead of in the request, by the operator.
- Lost the thread mid-drill; asked for the one-liner (good call).

## What I'd say in an interview (part 2)
- "Explicit deny from a guardrail. I didn't touch IAM. I made the request comply by adding the `Owner` tag in
  `default_tags`. Loosening the guardrail is only right if the rule itself is wrong."
- "Should engineers read IAM?" Low risk, helps self-diagnosis; the cost is reconnaissance if keys leak. Never write.

## Part 3 (2026-11-26, 15:08-16:25)
### Why `Owner` when we already have `Project`?
Two different policies, and the request must pass both:
| | ABAC (Nov 23, `operator.tf`) | Guardrail (`guardrails.tf`) |
|---|---|---|
| Type | Allow with a condition | Deny with a condition |
| Asks | which project? | who owns it? |
| Tag | `Project = sre-lab` (exact) | `Owner` present (any value) |
`Project` got the launch past the Allow; the missing `Owner` fired the Deny, and Deny wins.
Why `default_tags` and not just the instance: one place, ownership is useful on everything, guardrails tend to grow.

### The plan: predicted 0 / 7 / 0, got 2 / 5 / 0
Added `Owner = "Gopal Thakur"` to `default_tags` in `infra/level0/versions.tf`.
- 5 changes `~` ✔: key pair, SG, 3 SG rules exist in state and are missing the new tag.
- 2 adds `+`: `aws_instance.web` ✔ and `local_file.ansible_inventory` (I named the 2 `data.` lookups instead:
  data blocks are never created or counted). Rule: in state + code differs = change; in code, not in state = add.

### New error: the fix hit our own tag lock
```
UnauthorizedOperation: ... sre-lab-operator is not authorized to perform: ec2:CreateTags on resource:
...:security-group/sg-0f661e334a3e97f72 because no identity-based policy allows the ec2:CreateTags action.
```
(Same for the key pair.) Implicit deny. Tagging an **existing** resource = a separate `CreateTags` call; the Nov 23
`Ec2TagOnlyWhileCreating` statement only allows it inside a create call. `operator.tf` line 211 predicted it:
"If level0 ever changes a tag on an existing resource, the apply will fail here: by design."
Claude suggested `default_tags` without catching this. Side-effect action = drill 4's theme, arrived early.

Options:
- **A** destroy + apply: tags go on inside the create calls, which the lock allows. Fits a disposable lab.
- **B** `Owner` on the instance's `tags` only: works, existing 5 unchanged. Right when you can't destroy (prod).
- **C** loosen the tag lock: **rejected (my reason)**, it reopens the tag-laundering hole.
I first thought A would hit the same error. No: nothing exists after a destroy, so there is no "afterwards".

### What actually happened (CloudTrail, not memory)
```
16:03:40  RunInstances (+ replaced key pair and SG)      gt71              ← my admin apply: worked
16:06:44  ModifyInstanceAttribute, Revoke x3, Terminate  gt71              ← destroy, no -var (tfvars = gt)
16:07:05  DeleteKeyPair, DeleteSecurityGroup             gt71
16:09:09  Describe* only                                 sre-lab-operator  ← plan: 7 / 0 / 0
16:09:43  ImportKeyPair, CreateSecurityGroup, Authorize x3, RunInstances   sre-lab-operator ← apply: worked
```
**Ticket closed:** the operator brought the lab up, `Owner` sent inside each create call, no `CreateTags` at all.
Why 7 / 0 / 0 this time: the destroy emptied the state, so everything was created fresh. Same file both times.

### Admin "fixing" it: is that a security hole?
Running as gt71 worked because admin has `CreateTags` and the guardrail is attached to **the operator only**
(`guardrails.tf` line 23). Claude spotted that gap: "account-wide" guardrails that admins skip.
- Wrong move for the ticket: the operator still couldn't do it, it hides the problem, CloudTrail shows gt71.
- Admin bypass is by design (someone must be able to change the rules). Shrink and watch it:
  guardrails that must hold → **SCP** (applies to admins too); admin = break-glass, not daily work;
  no long-lived admin keys (SSO, MFA, short sessions); alert on admin activity from CloudTrail.
- Added to README Deferred (Level 11).

## Next (resume here)
1. **Lab is UP and costs money.** Next session: either run drill 4 on it, or first destroy as the operator:
   `terraform destroy -var aws_profile=sre-lab-operator` in `infra/level0`.
2. `terraform plan` in `infra/access` (as gt): drift check on the IAM side (not done).
3. Drill 4 (side-effect action): partly seen today (CreateTags); decide if a separate drill is still worth it.
4. Commit + PR #8: Nov 23 ABAC work + drill 3 (`guardrails.tf`, `versions.tf` Owner).
5. Optional: why did the 16:03 admin apply replace the key pair and SG instead of tagging them?

## Mistakes (part 3)
- Predicted 7 changes: forgot that what's not in state is an add.
- Named `data.` lookups as adds.
- Thought option A would fail the same way (missed that create-time tags are allowed).
- Ran the apply as admin right after agreeing it was the wrong move.
- Destroy without `-var`: ran as gt71 (second `-var` slip in this drill).

## What I'd say in an interview (part 3)
- "Two fences collided: a guardrail requiring a tag and a lock forbidding retagging. I didn't loosen either;
  I rebuilt so the tag went on at creation. In prod I'd tag only the new resource instead."
- "Admins can bypass identity policies, so must-hold guardrails go in SCPs, admin is break-glass with MFA and
  short-lived credentials, and CloudTrail alerts make any use visible. The logs showed exactly when it happened."
