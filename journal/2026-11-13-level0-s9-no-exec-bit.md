# Incident: app down, systemd 203/EXEC "Permission denied" on uvicorn. Level 0, 2026-11-13

**Scenario:** `s9`, from `chaos.sh` (the program loses its execute permission)
**Time to diagnose:** about 15 minutes  **Time to fix:** one command
**Used `reveal`?** No.
**Logged in with:** SSM Session Manager (as `ssm-user`).

## Symptom (what a user saw)
The app was down: no process listening on port 8000. `systemctl status webapp` showed
`activating (auto-restart) (Result: exit-code)` and `status=203/EXEC`. Main PID kept changing because systemd was restarting it
every few seconds (`restart counter is at 61` by the time I looked).

## Timeline
Times in IST. The server logs in UTC (IST = UTC + 5:30). Times before the fix are approximate.
- ~15:00  Baseline: `curl.exe -s http://<ip>:8000/health` from the laptop → `ok`
- ~15:05  `sudo /home/ec2-user/chaos.sh break s9`
- `systemctl status webapp` → `code=exited, status=203/EXEC`, `CPU: 1ms` (the program never really ran)
- 15:08 (09:38 UTC)  `sudo journalctl -u webapp -n 10 --no-pager` →
  `Failed to locate executable /opt/webapp/venv/bin/uvicorn: Permission denied` and
  `Failed at step EXEC spawning /opt/webapp/venv/bin/uvicorn: Permission denied`
- `ls -l /opt/webapp/venv/bin/uvicorn` → `-rw-r--r--. 1 webapp webapp`. Owner looked right (unlike s8), so at first I thought
  the permissions were fine. (Hypothesis: `daemon-reload` might help. Dropped it: the unit file hadn't changed.)
- `ls -l /opt/webapp/venv/bin/` → healthy neighbours like `fastapi` are `-rwxr-xr-x`; `uvicorn` was `-rw-r--r--`
  like `activate.fish`. **No `x`.**
- ~15:25  `sudo chmod +x /opt/webapp/venv/bin/uvicorn` → `systemctl status webapp` → `active (running)`;
  `curl.exe` from the laptop → `ok`

## Root cause
The execute bit was removed from `/opt/webapp/venv/bin/uvicorn` (`chmod a-x`). systemd runs `ExecStart=` with `execve()`,
and the kernel refuses to execute a file without `x` (`EACCES`). systemd reports that as `203/EXEC` + `Permission denied`.
The file existed and the owner was correct; only the mode was wrong.
In real life this happens when files are copied or unpacked by a tool that drops the mode (some zip/scp/Windows copies,
`git` on a filesystem without exec bits, a hand-made `cp` without `-p`), or after a careless `chmod -R 644`.

## What gave it away
`journalctl` said `Permission denied` at the **EXEC** step. Then comparing `ls -l` of the broken file against a
**healthy neighbour in the same folder** made the missing `x` obvious.

## Dead ends and lessons
- **Read the whole `ls -l` line, not just the owner.** In s8 the owner was the problem, so I checked the owner and stopped.
  `-rw-r--r--` vs `-rwxr-xr-x`: owner, group and others each get `r`, `w`, `x`.
- **`daemon-reload` only re-reads unit files.** Use it after editing a `.service` file, not as a general retry.
  systemd was already retrying on its own (`Restart=`).
- **`x` is only needed for files that are executed.** `activate.fish` has no `x` and is fine, because it's *sourced*
  (read by the shell), not run.
- **strace wouldn't have helped here:** there was no running process to attach to.
- **The answer was already in my cheat sheet** (`203/EXEC` table: "File isn't executable → `Permission denied` →
  `ls -l`: no `x` → `chmod +x`"). Check it as soon as I see a status code I've met before.

## How I'd detect it automatically next time
Unlike s8, the process is down, so a plain **liveness** check catches this:
1. An external check on `/health` (expects 200) alerts within a minute or two.
2. Alert when a systemd unit is in a **restart loop** (e.g. `NRestarts` rising, or the unit hitting `failed`).

## Experiment: does re-running Ansible fix it? (No.)
Broke s9 again and re-ran the playbook. **Prediction first:** section 2 sets owner and group but never `mode:`, and `pip`
won't reinstall uvicorn because it's already installed, so nothing restores the `x`. The final health check should fail.

Result matched the prediction:
```
fatal: ... GET /health from the server itself ... Connection refused  (after 5 retries)
PLAY RECAP: ok=11  changed=0  failed=1
```
- **`changed=0` doesn't mean healthy.** Ansible only enforces what the playbook declares. File mode isn't declared,
  so the drift was invisible to it.
- *"Start the service"* reported `ok` even though the unit was in a restart loop: `activating (auto-restart)` counts as started.
- **The post-deploy health check was the only thing that caught it.** Without it the run would have finished with no errors.
- Real protection against this class of drift: **immutable builds** (rebuild from a known-good image, Level 2 Docker)
  instead of repairing in place. Declaring `mode:` for every file pip installs doesn't scale.

## Follow-up: I made the playbook own uvicorn's mode
Added a task to [ansible/webapp.yml](../ansible/webapp.yml) (written by me, reviewed by Claude):
```yaml
    - name: Make uvicorn executable (systemd will run it directly, not via python -m uvicorn)
      ansible.builtin.file:
        path: /opt/webapp/venv/bin/uvicorn
        mode: "0755"
      notify: Restart webapp
```
Mistakes on the way, and lessons:
- Put `mode: "0755"` on the `recurse: true` ownership task first. That makes **every** file executable (`main.py`, `visits.log`,
  all of `venv/lib`). Target only the file that needs it (least privilege; also keeps the healthy-neighbour comparison useful).
- `path: /opt/webapp` (the folder, not the file), then `/opt/webapp/uvicorn` (missing `venv/bin/`). Copy paths from real evidence.
- `notify` indented under the module. It's a **task** setting (like `loop`, `when`), so it lines up with `ansible.builtin.file:`.

Tested: `break s9` → playbook → uvicorn task `changed`, handler restarted the app, health check passed. (Forgot to predict first.)

## Follow-up: re-running Ansible on `bad_execstart` (unit file says `uvicron`)
**Prediction:** `changed=2`, from the uvicorn task + the handler.
**Actual:** `ok=14 changed=2 failed=0`, but from the **systemd unit `copy` task** + the handler. The uvicorn task was `ok`,
because `restore` had already put its `x` back.
- **Right count, wrong reason.** Check *which* task changed, not just the number.
- **Ansible only fixes what it owns.** `copy` owns the whole unit file, so any content change is reverted. A file created by
  something else (pip) is only protected for the properties a task sets explicitly.
- In production, don't re-run the playbook blindly as a first fix: capture evidence first, then
  `ansible-playbook ... --check --diff` (dry run) to see the drift, then apply, then find out *why* it drifted.

## Next lab
Practise `ansible-playbook -i inventory.ini webapp.yml --check --diff`: break something, dry-run the playbook to **see** the drift
(which task, which lines), then apply for real and compare.
