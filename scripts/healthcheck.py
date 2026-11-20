# Health check for the webapp, with self-healing.
#
# Checks GET /health up to 3 times, 2 seconds apart (so one slow reply doesn't restart a healthy app).
# If all 3 fail, restarts it with systemctl, waits 5 seconds and checks once more, logging whether
# the restart fixed it.
#
# How it runs: healthcheck.timer starts healthcheck.service every minute, and the service
# runs this script once (Type=oneshot). Installed by Ansible to /usr/local/bin/healthcheck.py.
# Runs as root, because restarting a service needs root.
#
# Logs: print() goes to stdout, systemd passes stdout to journald.
# Read them with: journalctl -u healthcheck
#
# Every print() uses flush=True. Without it, Python buffers output that isn't going to a
# terminal and sends it all at once when the script ends, so journald stamps every line with
# the END time. Seen 2026-11-18: the error and the restart happened at :44 but were logged at :49.
# flush=True sends each line immediately, so each line gets the time it really happened.

import urllib.request  # makes the HTTP request to /health
import subprocess  # runs another program (systemctl)
import time  # for sleep()

url = "http://localhost:8000/health"  # localhost = the server itself; the script runs on the server


def is_service_healthy(url):
    """Return True if url answers with HTTP 200, False for anything else (error, timeout, other status)."""
    try:
        # timeout=3: give up after 3 seconds, so a hung app counts as unhealthy instead of
        # making the script wait forever.
        response = urllib.request.urlopen(url, timeout=3)
        if response.status == 200:
            return True
        else:
            return False
    except Exception as e:
        # Nothing answered at all (e.g. Errno 111 connection refused = app not running),
        # or urlopen raised for an error status like 500. Log why, then report unhealthy.
        print(f"Error checking service health: {e}", flush=True)
        return False


def restart_service():
    """Restart the webapp with systemctl. Same as typing: systemctl restart webapp"""
    print("Restarting webapp....", flush=True)
    subprocess.run(["systemctl", "restart", "webapp"])

def is_healthy_with_retries(url):
    for attempts in range(1,4):
        if is_service_healthy(url):
            return True
        print(f"Attempt {attempts} of 3 failed", flush=True)
        time.sleep(2)
    return False



# --- Main: this part runs when the script starts (the functions above only run when called) ---

if is_healthy_with_retries(url):
    print("Webapp is Healthy", flush=True)
else:
    restart_service()
    time.sleep(5)  # give uvicorn time to start before checking again
    if is_service_healthy(url):
        print("Webapp recovered after restart", flush=True)
    else:
        # A restart didn't fix it, so something else is wrong (bad config, missing file...).
        # A human needs to look: journalctl -u webapp
        print("Webapp still unhealthy after restart", flush=True)
