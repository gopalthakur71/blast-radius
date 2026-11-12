# Incident: `/` returns 500, app can't write its visits log. Level 0, 2026-11-10 and 2026-11-12

**Scenario:** `s8`, from `chaos.sh` (written for practising strace)
**Sessions:** diagnosed on 2026-11-10, broken again and fully solved on 2026-11-12 (as a refresher)
**Time to diagnose (2026-11-12):** about 25 minutes, including learning detours  **Time to fix:** one command
**Used `reveal`?** Only after fixing it, to confirm the diagnosis.
**Logged in with:** SSM Session Manager (as `ssm-user`), not SSH.

## Symptom (what a user saw)
`GET /` → `HTTP/1.1 500 Internal Server Error`, body `Internal Server Error`.
The server still answered (uvicorn header present), so the app was up but failing.

## Timeline (2026-11-12)
Times in IST. The server logs in UTC (IST = UTC + 5:30).
- Baseline before breaking: `curl -i` from WSL → `200 OK` (07:42:20 UTC)
- 13:16 (07:46:32 UTC)  `sudo /home/ec2-user/chaos.sh break s8`, then `curl -i localhost:8000` on the server → `500`
- `systemctl status webapp` and `journalctl -u webapp` → running, but a traceback ending in
  `PermissionError: [Errno 13] Permission denied: '/opt/webapp/data/visits.log'`
- `systemctl show -p MainPID --value webapp` → 4193
- 13:23 (07:53:07 UTC)  `sudo strace -f -p 4193 -e trace=accept4,recvfrom,sendto,openat,write -s 100`, with a curl from WSL:
  `[pid 4464] openat(... "/opt/webapp/data/visits.log", O_WRONLY|O_CREAT|O_APPEND ...) = -1 EACCES (Permission denied)`,
  then the app logged and sent the 500
- `ls -l /opt/webapp/data/` → `visits.log` owned by **root**
- `systemctl cat webapp` → `User=webapp`, `Group=webapp`
- `sudo chown webapp:webapp /opt/webapp/data/visits.log` → curl from WSL → `200 OK`
- `chaos.sh reveal s8` → matched the diagnosis. `chaos.sh restore s8` → curl still `200`

## Root cause
`visits.log` was changed to be owned by `root`. The app runs as `webapp`, and `/` opens that file for appending
on every request ([app/main.py](../app/main.py) line 27). The kernel refused the open (`EACCES`), Python raised
`PermissionError`, and FastAPI turned the unhandled exception into a 500.
In real life this happens when a script, backup restore, log rotation or manual fix is run with `sudo` and
creates or rewrites a file the app needs to write.

## What gave it away
`journalctl` named the file and the error. `strace` proved it at the kernel level (`openat = -1 EACCES`).
`ls -l` (owner `root`) next to `systemctl cat` (`User=webapp`) explained **why**.

## Dead ends and lessons
- Ran `curl localhost:8000` in WSL instead of on the server and got `Connection refused`. **Check the prompt**
  (`root@Gopal-Pc` = laptop, `sh-5.2$` = SSM on the server) before trusting a result.
- `EAGAIN` lines in strace are normal for a non-blocking server (`accept4`/`recvfrom` with nothing waiting).
  Judge an errno by which syscall returned it and how often, and compare with the healthy baseline.
  `EACCES` was the real failure.
- The `-e trace=` list is only a filter. `-e trace=%file` alone would have found this.
- My first guess was that a `/health` check would catch it. It wouldn't: `/health` doesn't touch the disk,
  so it kept returning 200 while every real visitor got a 500.

## How I'd detect it automatically next time
`/health` here is a **liveness** check: it only proves the process is serving HTTP, so it stays green.
To catch this:
1. **Alert on the 5xx rate of real traffic** (from the access log or, later, Prometheus): e.g. more than 5% of
   requests returning 5xx for 5 minutes. This catches any failure users actually see, whatever the cause.
2. **Check the real user path, not just `/health`:** an external check that requests `/` and expects 200.
3. Optionally, a **readiness** check that tests what the app depends on (here: can it write to `DATA_DIR`?).
