# Drill: make the health check run in dry runs (`check_mode: false`). Level 1, 2026-11-17

**Scenario:** follow-up to the 16 Nov `--check --diff` drill, where the `uri` health check gave a false `failed=1`
in every dry run. Fix it, then prove it on a healthy app and on a stopped app.
**Time:** 33 min (12:58-13:31), including rebuild and destroy
**Logged in with:** SSM Session Manager (`terraform output ssm_command`), as `ssm-user` (so `sudo`)

## The change (I wrote it)
One line on the existing health-check task in `ansible/webapp.yml`, in the same column as `register`/`retries`:

```yaml
    - name: GET /health from the server itself
      ansible.builtin.uri:
        url: http://localhost:8000/health
      register: health
      check_mode: false
      retries: 5
      delay: 3
      until: health.status == 200
```

First attempt was a **new task** (`debug:` with `check_mode: false` indented under it): wrong in two ways. It would
not touch the health check, and under `debug:` it is read as a module setting, which `debug` doesn't have.

**What it does:** "run this task for real, even in `--check`". Safe because a GET only reads.
In a normal run it does nothing (the task runs for real anyway).

## Timeline (IST)
- 12:58  Started. `curl.exe -s https://checkip.amazonaws.com` → IP same as `my_ip`
- ~13:00  `terraform apply` → 10 added. Wrote `check_mode: false` while it built (2nd attempt correct)
- ~13:13  `ansible-playbook -i inventory.ini webapp.yml` → `ok=14 changed=10 failed=0` (fresh server)
- ~13:17  `--check --diff`, healthy app → `ok=14 changed=2 failed=0`
- ~13:22  SSM in, `sudo systemctl stop webapp`; `curl -sS localhost:8000/health` → failed to connect
- ~13:27  `--check --diff`, app stopped → `ok=13 changed=3 failed=1` (`Errno 111 Connection refused`, `status: -1`)
- 13:31  `terraform destroy` → 10 destroyed (left the app stopped, no need to fix before destroy)

## Results
| Server state | Before (16 Nov) | After `check_mode: false` |
|---|---|---|
| Healthy | `failed=1` (false alarm) | `failed=0` |
| App stopped | `failed=1` (couldn't tell why) | `failed=1`, real: connection refused |

**Healthy run, `changed=2`:** both from one source. `pip` noise (can't compare in check mode, says `changed`) and the
`Restart webapp` handler it notifies (in check mode it only reports, doesn't restart). The health check itself
said `ok`, not `changed`: a read never reports a change.

**Stopped run, `changed=3`:** pip noise + handler + **real**: "Start the service and enable it at boot". In check
mode that task only *reported* it would start the app, so the app stayed down and the real health check caught it.
`status: -1` = no HTTP answer at all (a 500 would mean the app answered badly).

## Predictions
- Normal run on the new server: predicted `changed=1` (because I edited the playbook). **Wrong**: the server was
  brand new, so everything changes (`changed=10`). Also, `changed` counts changes on the **server**, not edits to
  the playbook. Lesson: before predicting, ask "what state is the server in right now?"
- Healthy dry run: `failed=0`. Right.
- Stopped dry run: start task `changed`, `failed=1`. Right.

## Lessons
- Playbook → **plays** (`- name:` + `hosts:` + `tasks:`) → **tasks** (`- name:` under `tasks:`) → **module**.
  Two `name`s, two levels. Task settings (`register`, `retries`, `notify`, `check_mode`) line up with the module name;
  module settings (`url`, `status_code`) go one level in.
- URI vs URL: every URL is a URI. Ansible's module is `uri`, its address parameter is `url`.
- `curl -sS`: `-s` hides progress and errors, `-S` brings errors back.
- A drift check that always shows `failed=1` trains people to ignore it. Remove false alarms so real ones stand out.
- `inventory.tf` exists because Ansible needs a host list, not only because of SSH. Ansible over SSM would still need
  one (instance IDs, plus an S3 bucket). A dynamic inventory (`aws_ec2` plugin) could replace the generated file.

## How I'd detect it automatically next time
Scheduled `--check --diff` with `check_mode: false` on read-only checks: alert on `failed > 0` (app really down) and on
`changed` beyond the known pip noise (drift). Possible follow-up: remove the pip noise too.
