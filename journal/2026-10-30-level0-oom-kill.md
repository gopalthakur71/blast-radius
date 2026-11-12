# Incident: app killed by the OOM killer. Level 0, 2026-10-30

**Scenario (fill in after solving):** memory leak via `/leak?mb=200` on a t3.micro (~1 GiB RAM)
**Time to diagnose:** ~15 min  **Time to fix:** auto-recovered (systemd restart)

## Symptom (what a user saw)
`curl http://<ip>:8000/leak?mb=200` returned nothing (connection dropped).
The next call worked again, but `leaked_mb_total` had reset to 200.

## Timeline
- 10:42  deployed the app by hand; `ss -tlnp` showed uvicorn on `0.0.0.0:8000`
- 10:52  `/error` → 500. Found the stack trace with `journalctl -u webapp` (bottom line = the error, first frame in my code = `main.py` line 75)
- later  `/leak` → nothing changed in `free -h`. `ps` showed VSZ ~335 MB but RSS ~41 MB (ps shows KiB!)
         (cause: the zero-filled buffer was only promised, not real RAM; fixed `main.py` to fill it with `\x01`)
- later  redeploy "did nothing": `grep` showed the old code was still in `/opt/webapp`, and `/tmp/main.py` didn't exist. The `scp` had failed (`$IP` not set in that window)
- later  redid scp → checked `/tmp/main.py` with `grep` → `cp` → `systemctl restart` → active (running)
- 11:33  `free -h`: 572 MB available. After 3 × `/leak?mb=200`: 41 MB available. The 4th call returned nothing
- 11:33  `leaked_mb_total` back to 200, available back to 659 MB → the process had restarted
- 11:33  `dmesg -T | grep -i 'out of memory'` → `Killed process 4906 (uvicorn) ... anon-rss:736552kB`
- 11:33  `journalctl -u webapp` → `status=9/KILL` → `oom-kill` → `Scheduled restart` → new PID

## Root cause
The app held on to memory and never released it (~720 MB anon-rss on ~1 GiB RAM). The kernel OOM killer
sent SIGKILL (signal 9) to the largest process. systemd's `Restart=on-failure` brought it back with
empty memory.

## What gave it away
The counter resetting, plus `dmesg`: `Out of memory: Killed process 4906 (uvicorn)`.

## Dead ends
- Watched `free -h` while the leak only *reserved* memory: VSZ grows, RSS doesn't. Judge memory by RSS.
- Misread `ps` numbers as MB; they are KiB.
- A deploy that silently failed at step 1 (scp). Every later step "worked" but changed nothing.
  Lesson: after a deploy, check the file on disk (`grep`) and that the process restarted (new PID).

## How I'd detect it automatically next time
- Alert on the service restarting: `journalctl -u webapp | grep oom-kill`, or NRestarts in `systemctl show webapp`
- Alarm on memory use on the instance (needs the CloudWatch agent; that's Level 3)

## Open question
The app came back on its own. With a slow real-world leak, what would users see over a week?
