# Incident: app down, systemd 203/EXEC "No such file or directory" although uvicorn exists. Level 0, 2026-11-16

**Scenario:** `s10`, from `chaos.sh` (the script's `#!` line names an interpreter that doesn't exist)
**Time to diagnose:** about 25 minutes  **Time to fix:** one `sed` command
**Used `reveal`?** No.
**Logged in with:** SSM Session Manager (`sh-5.2$`)

## Symptom (what a user saw)
App down. `systemctl status webapp` → `activating (auto-restart) (Result: exit-code)`, `status=203/EXEC`, `CPU: 1ms`,
and **no `CGroup` line** (no process running). Main PID kept changing as systemd retried.

## Timeline
Times in IST. The server logs in UTC (IST = UTC + 5:30). Times are approximate.
- ~18:28 (12:58 UTC)  `sudo /home/ec2-user/chaos.sh break s10`
- `systemctl status webapp` → `203/EXEC`
- `journalctl -u webapp` → `Failed to execute /opt/webapp/venv/bin/uvicorn: No such file or directory` and
  `Failed at step EXEC spawning /opt/webapp/venv/bin/uvicorn: No such file or directory`
- `ls -l /opt/webapp/venv/bin/uvicorn` → `-rwxr-xr-x ... Nov 16 12:58`. File exists, has `x`. (Hypothesis: some
  *other* file is missing. Right, but couldn't see which.)
- `sudo systemctl cat webbapp` → `No files found` (typo, two b's: not a clue. `status` showed the unit loaded fine)
- `ansible-playbook --check --diff` → no diff, only the check-mode health-check failure (see Dead ends)
- Found the 203/EXEC table in `CHEATSHEET.md` (row: "`No such file or directory` although the file exists")
- `head -1 /opt/webapp/venv/bin/uvicorn` → `#!/opt/webapp/venv/bin/python9`. Healthy is `python3` (from the
  `CGroup` line seen earlier today: `/opt/webapp/venv/bin/python3 /opt/webapp/venv/bin/uvicorn ...`)
- `ls -l /opt/webapp/venv/bin/ | grep python` → `python`, `python3`, `python3.9` (all symlinks to `/usr/bin/python3`). **No `python9`.**
- ~18:50  `sudo sed -i '1s/python9/python3/' /opt/webapp/venv/bin/uvicorn` → no manual restart: systemd's
  auto-restart retried and the app came back (`CGroup` back with `python3`)
- Verified: `curl -s localhost:8000/health` on the server → `ok`; from WSL `curl -sS http://<ip>:8000/health` → `ok`

## Root cause
uvicorn is a Python script. To run it, the kernel reads the `#!` line and starts the program named there. That
line was changed to `python9`, which doesn't exist. The kernel returns `ENOENT` ("No such file or directory"), and
systemd reports it under the **script's** name, so the message points at a file that is really there.

## What gave it away
- The contradiction: "No such file" vs `ls` showing the file. My cheat sheet has exactly this row.
- `ls -l` time changed from `11:51` to `12:58`: the **contents** were edited (mode was fine).
- `head -1` vs the healthy `CGroup` line (`python3`).

## Dead ends
- `systemctl cat webbapp`: typo, not a missing unit. Check spelling before trusting "not found".
- `ansible-playbook --check --diff`: **no diff**, because no task manages uvicorn's *contents* (pip created it; my task
  only owns its mode). A clean drift check doesn't mean a healthy server. The health check failed only because check
  mode skips the request, so it says nothing about whether the app is up.
- `curl -s localhost:8000/health` in WSL → nothing: wrong machine again, and `-s` hid the error. With `-sS` it showed
  `Failed to connect ... after 0 ms` (instant = refused).

## Lessons
- `python3.9` is not `python9`. Linux matches names exactly.
- A missing `CGroup` line in `systemctl status` = no process running.
- `Restart=` in the unit means systemd keeps retrying; fix the file and it recovers on its own. `daemon-reload` is only
  for unit-file changes.
- `curl -sS`: silent, but still shows errors. Plain `-s` hides them.

## How I'd detect it automatically next time
- Alert on the unit being down / restart count rising (`systemctl show webapp -p NRestarts`), plus an external health check.
- File integrity monitoring on `/opt/webapp/venv/bin/` would catch the content change before the next restart.
- Make Ansible own it: e.g. reinstall the venv packages when the script is wrong, or rebuild the venv each deploy
  (later: the container image at Level 2 makes this whole class of drift go away).
