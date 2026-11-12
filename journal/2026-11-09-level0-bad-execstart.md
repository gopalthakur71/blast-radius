# Incident: app down, service file points to a program that doesn't exist. Level 0, 2026-11-09

**Scenario (fill in after solving):** `bad_execstart`, from `chaos.sh`
**Time to diagnose:** about 25 minutes (estimated from the log)  **Time to fix:** about 6 minutes
**Total outage:** 30 minutes, 16 seconds (16:50:46 to 17:21:02 IST)
**Failed start attempts:** 558

## Symptom (what a user saw)
`curl.exe -i --max-time 10 http://34.207.112.21:8000/health` failed with `curl: (7) Could not connect to server`
after 4 to 7 seconds. It failed well before the 10-second limit, so it wasn't a firewall timeout.

## Timeline
All times IST. Times marked exact come from the server's log or the curl response. Steps without a time
happened in this order, but weren't timed.

- 16:50:46 (exact)  `chaos.sh break` took effect. First `Failed to locate executable` in the log.
- ran `curl` from the laptop → error 7 in 4 to 7 seconds. Looks like connection refused, not a timeout.
- ran `sudo ss -tlnp` → only `sshd` on port 22, nothing on 8000. The app isn't listening on any port, so the problem is on the server, not the firewall.
- ran `systemctl status webapp --no-pager` → `activating (auto-restart)`, `code=exited, status=203/EXEC`. Systemd couldn't launch the program, so the app's code never ran.
- ran `systemctl cat webapp --no-pager` → read the `ExecStart=` line. (hypothesis: the app files weren't copied to `/opt/webapp`)
- ran `sudo ls -l /opt/webapp/venv/bin/` → the files are there, so that hypothesis was wrong.
- tried `daemon-reload` and `restart` → still `activating`, because the file hadn't changed.
- 17:15 (approx)  ran `sudo journalctl -u webapp -b --no-pager | tail -n 15` → `Failed to locate executable /opt/webapp/venv/bin/uvicron`.
- root cause found: compared the journal with the `ls` list. The file is `uvicorn`, and the service file said `uvicron`.
- fixed with `sudo sed -i 's#/uvicron #/uvicorn #' /etc/systemd/system/webapp.service`, then `sudo systemctl daemon-reload`.
- 17:21:02 (exact)  app came back on systemd's next retry (`Uvicorn running on http://0.0.0.0:8000`).
- 17:21:43 (exact)  verified from the laptop with the same `curl` command → `200 OK`, `{"status":"ok"}`.
- 17:22:22 (exact)  ran `chaos.sh restore` to clear the chaos state.

## Root cause
The `ExecStart=` line in `/etc/systemd/system/webapp.service` had a typo: `uvicron` instead of `uvicorn`.
Systemd couldn't find that file, so it exited with `203/EXEC` and retried every few seconds. Nothing ever
listened on port 8000. Editing the file wasn't enough by itself: systemd keeps a copy in memory, so it
needed `daemon-reload` to pick up the fix.

## What gave it away
The journal line naming the exact file systemd couldn't find, compared letter by letter with the `ls` list.

## Dead ends
- Suspected the app files hadn't been copied. `ls` showed they had, and `/health` had worked just before the break.
- Tried `daemon-reload` and `restart` before fixing anything. Retrying can't help when every attempt reads the same wrong line.
- First looked at the `Peer Address:Port` column in `ss` and saw `*`. The port the server listens on is in `Local Address:Port`.
- My first `journalctl` failed on syntax. It needs `--no-pager` with two dashes and `|` before `tail`.

## How I'd detect it automatically next time
- An outside health check on `/health` that alerts after 1 to 2 failures. This catches it the way a user would.
- An alert on the service restart count (`systemctl show webapp -p NRestarts`). It failed 558 times with nobody notified.
- A log alert for `status=203/EXEC`, or for `Failed to locate executable`.

## Also happened this session
Before the break, Ansible failed with `Connection timed out` on port 22. My home IP had changed, and
`terraform.tfvars` still had the old one, so the firewall dropped the connection. Updating `my_ip` and
applying fixed it. A timeout usually means a firewall; `Connection refused` means the server answered but
nothing was listening.
