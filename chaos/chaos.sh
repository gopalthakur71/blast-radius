#!/usr/bin/env bash
# SRE lab chaos script. Run it ON the instance:
#   sudo ./chaos.sh break      # break something at random, without saying what
#   sudo ./chaos.sh reveal     # gave up? shows what broke and a hint
#   sudo ./chaos.sh restore    # undo the break (after you've fixed it yourself, or to reset)
#
# Spoiler warning: the scenarios are defined below. Practice works best if you don't read them.
set -euo pipefail

STATE=/root/.chaos-state
UNIT=/etc/systemd/system/webapp.service
APP_DIR=/opt/webapp
FILL=/var/cache/.lab-fill.img
HOG=/usr/local/bin/lab-indexer
UVICORN=/opt/webapp/venv/bin/uvicorn
UVICORN_BAK=/root/.chaos-uvicorn.bak

scenarios=(stop_service fill_disk bad_execstart wrong_port cpu_hog mem_hog bad_perms s8 s9 s10)

reload_and_restart() {
  systemctl daemon-reload
  systemctl restart webapp || true
}

# --- Scenarios: s_<name> breaks, r_<name> restores ----------------------------

s_stop_service() { systemctl stop webapp; }
r_stop_service() { systemctl start webapp; }

s_fill_disk() {
  local avail_kb
  avail_kb=$(df --output=avail -k / | tail -1)
  fallocate -l "$(( avail_kb - 64 ))K" "$FILL"
}
r_fill_disk() { rm -f "$FILL"; }

s_bad_execstart() {
  sed -i 's#/opt/webapp/venv/bin/uvicorn #/opt/webapp/venv/bin/uvicron #' "$UNIT"
  reload_and_restart
}
r_bad_execstart() {
  sed -i 's#/opt/webapp/venv/bin/uvicron #/opt/webapp/venv/bin/uvicorn #' "$UNIT"
  reload_and_restart
}

s_wrong_port() {
  sed -i 's/^Environment=PORT=8000$/Environment=PORT=8080/' "$UNIT"
  reload_and_restart
}
r_wrong_port() {
  sed -i 's/^Environment=PORT=8080$/Environment=PORT=8000/' "$UNIT"
  reload_and_restart
}

s_cpu_hog() {
  cp /usr/bin/yes "$HOG"
  for _ in 1 2; do
    setsid nohup timeout 1800 "$HOG" > /dev/null 2>&1 &
  done
}
r_cpu_hog() { pkill -f "$HOG" || true; rm -f "$HOG"; }

s_mem_hog() {
  # Grows by 20 MB/s to about 900 MB on a 1 GiB box, then holds. Expect the OOM killer.
  setsid nohup timeout 1800 python3 -c '
import time
hold = []
for _ in range(45):
    hold.append(bytearray(20 * 1024 * 1024))
    time.sleep(1)
time.sleep(1800)
' > /dev/null 2>&1 &
}
r_mem_hog() { pkill -f "bytearray\(20" || true; systemctl restart webapp; }

s_bad_perms() {
  chown root:root "$APP_DIR"
  chmod 700 "$APP_DIR"
  systemctl restart webapp || true
}
r_bad_perms() {
  chown webapp:webapp "$APP_DIR"
  chmod 755 "$APP_DIR"
  systemctl restart webapp
}

# s8: the visits log becomes read-only for the app user. The service stays up, but / returns 500.
s_s8() {
  local f="$APP_DIR/data/visits.log"
  touch "$f"
  chown root:root "$f"
  chmod 644 "$f"
}
r_s8() { chown webapp:webapp "$APP_DIR/data/visits.log"; }

# s9 and s10 are other ways to get 203/EXEC. The file is there, but systemd still can't run it.
# Both keep a copy of the original (cp -p keeps owner and mode) and put it back on restore.
# s9: the program loses its execute permission.
s_s9() {
  cp -p "$UVICORN" "$UVICORN_BAK"
  chmod a-x "$UVICORN"
  systemctl restart webapp || true
}
r_s9() { cp -p "$UVICORN_BAK" "$UVICORN"; rm -f "$UVICORN_BAK"; systemctl restart webapp; }

# s10: the program's #! line points to an interpreter that doesn't exist ("No such file", yet the file is there).
s_s10() {
  cp -p "$UVICORN" "$UVICORN_BAK"
  sed -i '1s#^\#!.*#\#!/opt/webapp/venv/bin/python9#' "$UVICORN"
  systemctl restart webapp || true
}
r_s10() { cp -p "$UVICORN_BAK" "$UVICORN"; rm -f "$UVICORN_BAK"; systemctl restart webapp; }

# --- Hints shown by `reveal` -------------------------------------------------

hint() {
  case "$1" in
    stop_service)  echo "The service was stopped. Look at: systemctl status webapp, then ss -tlnp (nothing on :8000 means 'connection refused')." ;;
    fill_disk)     echo "The root disk was filled. Look at: df -h, then sudo du -xh / --max-depth=2 | sort -rh | head. The app 500s because it can't write visits.log." ;;
    bad_execstart) echo "ExecStart points to a binary that doesn't exist. Look at: systemctl status webapp (status=203/EXEC), then systemctl cat webapp." ;;
    wrong_port)    echo "The app now listens on another port. Look at: ss -tlnp and compare to what the security group allows." ;;
    cpu_hog)       echo "Two processes are burning CPU. Look at: uptime, top (sort by P), and in CloudWatch, CPUCreditBalance falling." ;;
    mem_hog)       echo "Something is eating RAM. Look at: free -m, ps --sort=-rss, and dmesg -T | grep -i oom. Who got killed?" ;;
    s8)            echo "The app can't write its visits log (the service itself is fine). Look at: curl -i (500), journalctl (PermissionError), strace -f -p <MainPID> -e trace=openat (EACCES), then ls -l /opt/webapp/data." ;;
    bad_perms)     echo "The app user can't enter its own directory. Look at: systemctl status (status=200/CHDIR), then ls -ld /opt/webapp." ;;
    s9)            echo "203/EXEC, but the file exists: it lost its execute bit. Look at: journalctl -u webapp (Permission denied), then ls -l /opt/webapp/venv/bin/uvicorn (no x)." ;;
    s10)           echo "203/EXEC with 'No such file', but the file exists: its #! line names a missing interpreter. Look at: journalctl -u webapp, then head -1 /opt/webapp/venv/bin/uvicorn." ;;
  esac
}

# --- Commands ----------------------------------------------------------------

[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }

case "${1:-}" in
  break)
    if [[ -f $STATE ]]; then
      echo "Something is already broken. Fix it, then run: sudo $0 restore"
      exit 1
    fi
    name="${2:-${scenarios[RANDOM % ${#scenarios[@]}]}}"
    declare -F "s_$name" > /dev/null || { echo "Unknown scenario: $name"; exit 1; }
    echo "$name" > "$STATE"
    chmod 600 "$STATE"
    "s_$name"
    echo "Something just broke. Start from the outside, as a user would: curl the app from your laptop."
    ;;
  reveal)
    [[ -f $STATE ]] || { echo "Nothing is broken right now."; exit 0; }
    name=$(cat "$STATE")
    echo "Scenario: $name"
    hint "$name"
    ;;
  restore)
    [[ -f $STATE ]] || { echo "Nothing to restore."; exit 0; }
    name=$(cat "$STATE")
    "r_$name"
    rm -f "$STATE"
    echo "Restored '$name'. Check the app: curl -s localhost:8000/health"
    ;;
  *)
    echo "Usage: sudo $0 break [scenario] | reveal | restore"
    exit 1
    ;;
esac
