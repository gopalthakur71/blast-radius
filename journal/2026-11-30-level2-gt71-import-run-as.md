# gt71 into Terraform (import), gt71 Run As works. Level 2, 2026-11-30

**Status:** done. 16:03-17:35 (92 min). Squash-merged as `1b7b17c`; lab destroyed (7/7, predicted ✔).
**Logged in with:** laptop CLI `gt` (level0 apply, `infra/access` import + applies, SSM session); WSL Ansible.

## 1. Rebuild
- Lab was down (`describe-instances` empty in us-east-1, as gt71). Destroy after Nov 29 wasn't logged.
- level0 apply **as gt (admin)**, not the operator: 7 added. Instance `i-015dc35b3962bb32e`, IP `35.172.215.105`.
- `checkip` = `my_ip` in tfvars ✔, but checked **after** apply (cheat sheet says before).
- Ansible first try: `No inventory was parsed` → both plays skipped. Cause: no `-i`, and `ansible.cfg` is ignored in
  a world-writable folder (`/mnt/e`) — already in CHEATSHEET line 96. Fix: `ansible-playbook -i inventory.ini webapp.yml`.
- Fresh deploy: predicted changed=19 or 21, real **`ok=21 changed=17`**. I remembered `ok`, not `changed`.
  `changed` = `ok` minus read-only tasks (Gathering Facts, the health check play).

## 2. gt71 Linux user (must exist BEFORE the Run As tag)
- Added 2 tasks to [webapp.yml](../ansible/webapp.yml), copying the `sre-lab-operator` pair: create user, then
  `/etc/sudoers.d/gt71` with `visudo -cf` check. First draft missed the create-user task.
  Without it the play still **passes** (visudo checks syntax, not that the user exists) → Run As would fail later, quietly.
- Re-run: predicted `changed=2` ✔. `ok` went 21 → 22, not 23: the Restart webapp handler didn't fire this time.
- `ansible web -i inventory.ini -a "id gt71"` → `uid=1002(gt71)`. Ad-hoc `-a` always says CHANGED (it can't tell).

## 3. Decision: tag by hand (A) or import gt71 into Terraform (B)? → B
- gt71 was made by hand on 2025-05-22; no `.tf` file described it. A = fast, but drift. B = in code, reviewed in a PR.
- Risk of B: Terraform now owns the only admin. Guard: `lifecycle { prevent_destroy = true }`.
- `get-user` showed 2 existing tags: `gopal = ijor` and `AKIA...WIUY = "to run with cli"`. The second is an
  **access key description**: AWS stores it as a tag named after the key ID.
- `tags` on `aws_iam_user` is **authoritative** (full list): anything not in code gets removed. Same rule that
  deleted the default egress rule on the level0 security group.
- Repo will go public → key ID must not be in code. `variable "admin_private_tags"` (`map(string)`, default `{}`),
  value in `infra/access/terraform.tfvars` (git-ignored by `*.tfvars`; `!*.tfvars.example` re-includes examples).
- My mistakes on the way: `name = var.gt71` (undeclared), `name = gt71` (no quotes = reference),
  `prevent_destroy` outside `lifecycle`, a `string` variable passed to `merge()` (needs maps), copied comment.

## 4. Import, plan, apply
- `terraform import aws_iam_user.admin gt71` → state now links code to the real user. Changes nothing in AWS.
  Drift detection starts **after** import (before it, Terraform doesn't know the user exists).
- Plan: predicted a change ✔. `tags` unchanged (code captured both) — the real proof. Changes:
  `+ force_destroy = false` (Terraform-only, state only) and `tags_all + ManagedBy, Project` (provider `default_tags`).
  Applied on its own first: one change per apply.
- Added `SSMSessionRunAs = "gt71"`: predicted 1 to change, only that tag ✔. Applied.

## 5. Proof
- `aws ssm start-session --target i-015dc35b3962bb32e` (as gt) → session `gt71-...`, `whoami` = **gt71**
  (predicted ✔). Prompt `sh-5.2$`: Session Manager starts `sh`.

## Mistakes
- Built as admin "to avoid operator errors": that hides permission gaps, the point of Level 2.
- 203/EXEC quiz: said "daemon-reload" (that's part of the fix; 203 = systemd couldn't exec the `ExecStart` program).
- Skipped 3 predictions (IP, `id gt71`, what the plan would change).

## What I'd say in an interview
- "How do you bring a hand-made resource under Terraform?" Write a block that matches it, `terraform import`, then
  `plan` must show no change to what matters (here: tags). Authoritative arguments mean code is the full list.
  Guard critical things with `prevent_destroy`; keep account-specific values in git-ignored tfvars.
- "Why not build as admin?" Saves time, but hides missing permissions and widens blast radius. Day to day: the
  operator, so gaps show up early and mistakes stay inside the tag fence.

## Next
- Commit + PR `ssm-runas-gt71`. OOM refresher (due 12-01). Docker.
