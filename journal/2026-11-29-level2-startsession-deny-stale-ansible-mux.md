# StartSession fence proved, tag refresher, stuck Ansible run. Level 2, 2026-11-29

**Status: paused 13:36.** 12:10-12:41 + 13:09-13:36 (58 min). Branch `ssm-runas-gt71`, uncommitted.
**Logged in with:** laptop CLI, `gt` (test instance) and `sre-lab-operator` (start-session, level0 apply); WSL Ansible.

## 1. Untagged instance: does the StartSession fence say no? (finishes Nov 28 section 5)
- As `gt`: `aws ec2 run-instances ... --instance-type t3.micro` with **no tags** → `i-0c731539fa1e07902`.
- Predicted: "no identity-based policy allows" (implicit deny). ✔
- Result, as the operator:
  `not authorized to perform: ssm:StartSession on resource: ...instance/i-0c731539fa1e07902 because no identity-based policy allows the ssm:StartSession action`
- Why implicit: `SsmStartSessionOnLabInstances` allows only when `ssm:resourceTag/Project = sre-lab`. Untagged → condition
  false → no Allow. **Explicit** deny needs a matching **Deny statement**; the only one (`account-guardrails`) covers
  `RunInstances`, not `StartSession`. My first reason ("this kind of instance") was off.
- Terminated as `gt` → `shutting-down`.

## 2. Refresher: can the operator tag its way in?
- My first answer: "no, the operator has no tag write". **Too broad**: it has `ec2:CreateTags`, but only with a condition.
- Proof in the file, [operator.tf](../infra/access/operator.tf), statement `Ec2TagOnlyWhileCreating` (lines 218-232):
  `test = StringEquals`, `variable = ec2:CreateAction`, `values = RunInstances, CreateSecurityGroup, ...`.
  A standalone `create-tags` has **no** CreateAction → false → implicit deny. Terraform tags at birth
  (`TagSpecifications` inside `RunInstances`), so that's allowed.
- `DeleteTags`: only in comments (lines 68, 215). Searched the **whole** `infra/access` folder, not just one file:
  permissions come from every attached policy.
- Tag laundering = **adding** the lab tag to an outside resource, not changing an existing tag.

## 3. Rebuild
- `my_ip` unchanged (`223.190.82.92`). level0 apply as operator: predicted 7/0/0 ✔. Instance `i-0d40e6e2196ce6e6b`.
- Ansible fresh deploy: predicted `changed=17` ✔ (`ok=19`).

## 4. Incident: re-run stuck at "Gathering Facts"
- Symptom: playbook hangs on the first task. An earlier run had been interrupted.
- Layer by layer:
  1. Hang = **timeout**, not refused → suspected my home IP changed. `checkip` = `.92`, same as tfvars. ✘ not it.
  2. `Test-NetConnection 3.91.9.99 -Port 22` → `TcpTestSucceeded : True` → network + SG fine.
  3. `ssh -i ~/.ssh/sre-lab ec2-user@3.91.9.99 uptime` → works, load 0.00 → server + SSH fine.
  4. So it's Ansible on my side. `ps aux | grep -E "ansible|ssh"` →
     `ssh: /root/.ansible/cp/75e4872e6c [mux]`, started 07:34 UTC (13:04 IST).
- Cause: Ansible keeps one shared SSH connection (the **mux master**, socket in `~/.ansible/cp/`) for reuse, normally
  closed 60 s after it goes idle (`ControlPersist`). The interrupted run likely left it half-busy, so it never went idle
  and new runs waited on it.
- Fix: `kill 1161` → re-run: `ok=20 changed=0` (predicted ✔) → the first deploy had finished.
- Same pattern in Docker: interrupted jobs leave things (container name in use, dnf lock, build cache, hung daemon).

## 5. Next (not started)
- gt71 Run As: Linux user `gt71` via Ansible **first** (copy the `sre-lab-operator` tasks in `ansible/webapp.yml`),
  then `SSMSessionRunAs = gt71` tag in `infra/access`. Tag first = session fails ("RunAs user does not exist"),
  no fallback → admin locked out of SSM.
- OOM refresher (due 12-01). Commit + PR.

## Mistakes
- Skipped predictions on `DeleteTags` and `Test-NetConnection`; didn't paste the terminate output until asked.
- "No tag write at all" (it's conditional); "this kind of instance" as the reason for implicit deny.
- Said "public IP changed" without saying whose (mine, not the server's).
- Order question answered vaguely ("there would not be any other user").

## What I'd say in an interview
- "Could someone tag an outside instance to get in?" No: tags can only be set in the same call that creates the
  resource (`ec2:CreateAction`), and there's no `DeleteTags` Allow, so nothing can move in or out of the fence.
- "Ansible hangs but SSH works. What now?" Check layer by layer (TCP, then plain SSH, then the tool). If plain SSH
  works, look for a stale ControlPersist master (`ps`, `~/.ansible/cp/`), kill it, re-run. Idempotent re-run proves the state.
