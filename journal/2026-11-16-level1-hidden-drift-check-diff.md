# Drill: hidden drift (uvicorn lost its execute bit) found with `--check --diff`. Level 1, 2026-11-16

**Scenario:** `s9` done by hand (`chmod 644` on uvicorn) **while the app was running**, so nothing broke yet
**Time to detect:** one dry run  **Time to fix:** one real run
**Logged in with:** SSH as `ec2-user`, later SSM Session Manager (`sh-5.2$`)

## Symptom (what a user saw)
Nothing. That's the point of this drill. After the `chmod`:
- `curl -s localhost:8000/health` → `{"status":"ok"}`
- `systemctl status webapp` → `active (running) since 11:52:12 UTC` (started by the deploy, before the `chmod`)

The execute bit is only checked when a program **starts**. The running process was already loaded, so it didn't
notice. The server had drifted from the playbook, but every health check said fine. A **time bomb**: the next
restart, deploy or reboot would fail with `203/EXEC`.

## Timeline
Times in IST. The server logs in UTC (IST = UTC + 5:30).
- 17:14  Started. Home IP had changed: updated `my_ip` in `terraform.tfvars` (first typo `81` instead of `87`, caught before apply)
- ~17:18  `terraform apply` → 10 added. `ansible-playbook` → `ok=14 changed=10 failed=0`
- Side finding: `ls -l ansible/inventory.ini` in WSL → `-rwxrwxrwx root root`, although Terraform asks for `0644` (see Lessons)
- `sudo chmod 644 /opt/webapp/venv/bin/uvicorn` → `ls -l` shows `-rw-r--r--`. `curl` and `systemctl status` still healthy
- `ansible-playbook -i inventory.ini webapp.yml --check --diff` → `ok=13 changed=3 failed=1`
- Server after the dry run: still `0644`, still `since 11:52:12` → **`--check` changed nothing**
- 18:20 (12:50 UTC)  `ansible-playbook -i inventory.ini webapp.yml --diff` → `ok=14 changed=2 failed=0`
- Server: `-rwxr-xr-x`, `active (running) since 12:50:20 UTC` (handler restarted it)

## Reading the dry run: real drift vs noise
| Task | Dry run said | Really |
|---|---|---|
| Install Python packages into a virtualenv | changed (no diff) | **Noise.** The pip module with a requirements file doesn't compare in check mode; it just says `changed`. The real run said `ok` |
| Make uvicorn executable | changed, diff `"mode": "0644"` → `"0755"` | **Real drift** (my `chmod`) |
| Restart webapp (handler) | changed | **Consequence** of the two above. In check mode it did not really restart |
| GET /health | **failed**: `'dict object' has no attribute 'status'` | **Noise.** In check mode `uri` skips the request, so `register: health` has no `status` key for `until: health.status == 200` |

Rule of thumb: **a `changed` with a diff is evidence; a `changed` with no diff may be noise.** Read *why* a task failed,
not just the count.

## Predictions (made before each run)
| Prediction | Result |
|---|---|
| Dry run: 1 task changes | Real drift: yes, 1. The count said 3 (noise + handler) |
| It's the uvicorn task | ✅ |
| Handler runs | ✅ Reported as changed; really ran only in the real run |
| Dry run doesn't put `x` back | ✅ Still `0644` afterwards |
| Real run: 2 changed, health check passes, pip `ok` | ✅ all three |
| After real run: `x` back, new start time | ✅ `-rwxr-xr-x`, `since 12:50:20` |
| **"The restart puts `x` back"** | ❌ The **uvicorn task** put it back. The handler only restarts, and a restart can't add `x` (without the task it would have failed with `203/EXEC`) |

## Root cause
A manual `chmod` on a file Ansible manages. Health checks can't see this kind of drift because they test what is
running **now**, not what is **configured**.

## What gave it away
`--check --diff` on the uvicorn task: file, setting, current value and wanted value, without touching the server.

## Lessons
- `--check` = don't change anything. `--diff` = show old vs new. They are separate switches. Look first
  (`--check --diff`), then do (`--diff`), and make sure the real run shows the same changes you reviewed.
- **Tasks fix state, handlers make the app pick it up.** For code/config a restart is what makes a change take effect.
  Here the running app didn't need `x` at all; fixing it defused the *next* start.
- `ls -l` shows when the **contents** last changed (`11:51` all day); `chmod` doesn't change it.
- `register: x` saves a module's result as a dictionary; `x.status` reads one key. If the key is missing → `'dict object' has no attribute ...`.
- Ansible runs tasks in **file order**. Terraform ignores file order and uses its **dependency graph**.
- WSL shows files on `E:` (Windows NTFS via drvfs) as `rwxrwxrwx root root`, so Terraform's `file_permission = "0644"`
  does nothing when Terraform runs on Windows. Matters later: Ansible ignores an `ansible.cfg` in a world-writable folder.
  Fix options (later): `metadata` mount option in `/etc/wsl.conf`, or keep the repo in WSL's own file system.
- Wrong machine again: ran `curl -s localhost:8000/health` in PowerShell on the laptop. Check the prompt first. In
  PowerShell, `curl` is `Invoke-WebRequest`; use `curl.exe`.

## How I'd detect it automatically next time
- Run `ansible-playbook --check --diff` on a schedule (nightly, from cron or CI) and alert when `changed` > 0.
  Tune the playbook first so noise tasks don't trigger it (e.g. `check_mode: false` on the read-only health check).
- File integrity monitoring (AIDE, auditd, osquery, Wazuh) on the venv and unit files: alerts on mode, owner or content changes.
- Prevent it: no hand edits on servers; changes go through the playbook and a PR. Replace servers instead of fixing them.

## Follow-ups
- [ ] Make the health check work in check mode (`check_mode: false` on the `uri` task). Small task for me to write.
- [ ] Decide on the WSL / `E:` permissions fix.
- [ ] Chaos `s10` (bad `#!` line).
