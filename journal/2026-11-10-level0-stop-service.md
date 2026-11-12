# Incident: app down, service stopped. Level 0, 2026-11-10

**Scenario (fill in after solving):** `stop_service`, from `chaos.sh` (random pick)
**Time to diagnose:** about 15 minutes  **Time to fix:** one command
**Total outage:** about 14 minutes (13:02 to 13:16 IST; the fix was confirmed with a 200 at 07:46:34 UTC)
**Used `reveal`?** Only after fixing it, to confirm the diagnosis.

## Symptom (what a user saw)
`curl.exe -s http://54.173.68.35:8000` printed nothing. `-s` hides errors, so it told me nothing.
`curl.exe -v --max-time 15 ...` showed the real error: `connect ... failed: Connection refused` after about 3 seconds.
Refused (fast) rather than a timeout (slow): the server answered "nothing here", so the firewall was fine and nothing was listening on 8000.

## Timeline
Times in IST. The server logs in UTC (IST = UTC + 5:30).
- 13:02 (exact, from the log: 07:32:03 UTC)  `chaos.sh break` stopped the service
- curl from the laptop → empty; re-ran with `-v` → `Connection refused`
- `systemctl status webapp` → `inactive (dead)`
- `journalctl -u webapp --no-pager -n 50` → `Application shutdown complete`, `Deactivated successfully`, `Stopped webapp.service`
- `systemctl is-enabled webapp` → `enabled`, so boot behaviour wasn't broken. Only a start was needed
- `sudo systemctl start webapp`
- 13:16 (exact, 07:46:34 UTC)  `curl -v` → `HTTP/1.1 200 OK` with the app's JSON. Access log showed the request from `223.190.81.101`
- `chaos.sh reveal` → `stop_service`, so the diagnosis was correct

## Root cause
The service was stopped on purpose (`systemctl stop`). It didn't crash: the log shows a clean shutdown
(`Application shutdown complete`, then systemd's `Deactivated successfully` and `Stopped`). After a crash you'd
see an exit code or signal instead (e.g. `status=9/KILL` in the OOM incident) and systemd trying to restart it.

## What gave it away
`curl -v` → `Connection refused`, then `systemctl status` → `inactive (dead)`.

## Dead ends
- `curl -s` hid the error. Use `-v` or `-i` when something is wrong.
- I read "Waiting for application startup" after the restart as "not started yet". The very next line is
  "Application startup complete". Read the whole sequence, and trust a real request (200 OK) over a single log line.
- I was going to `start` **and** `enable` it. `is-enabled` showed enable wasn't broken. Change only what is broken,
  or you won't know which change fixed it.

## How I'd detect it automatically next time
An external health check on `/health` every minute (e.g. CloudWatch Synthetics or a simple uptime checker) that alerts
after 2 failures. Nothing inside the server can report "I'm stopped", so the check has to come from outside.
