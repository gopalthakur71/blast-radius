# Container on EC2, OOM kill and restart policy. Level 2, 2026-12-30

**Result:** `webapp:90ff4f8` ran on the lab server from ECR. I broke it with a memory limit, proved the cause, and made it restart by itself.
**Time:** 17:00-18:36 (96 min). Server destroyed, `terraform state list` empty.

## 1. Drift left by an unfinished destroy
- `terraform plan` said **5 to add**; I predicted 7 (fresh build). Missing from the list: the security group and the key pair.
- Both still existed in AWS and in the state. CloudTrail (Dec 4, 16:19): Terraform, as `sre-lab-operator`, removed the 3 rules and
  terminated the instance, but never called delete for the group or the key. The state file was next written on Dec 5 at 10:16.
- Likely cause (not proven): the laptop slept while Terraform waited for the instance to terminate.
- "Changes made outside of Terraform" only means *state and AWS don't match*. It does not mean someone used the console.
- **Habit:** after every destroy, `terraform state list` must print nothing.

My home IP had also changed (only the last number), so ports 22 and 8000 timed out. New `my_ip` in `terraform.tfvars`: 2 to change (predicted ✔).

## 2. Running the container
| Problem | Evidence | Fix |
|---|---|---|
| `Cannot connect to the Docker daemon` | `systemctl status docker` = inactive | `sudo systemctl enable --now docker` |
| `bind: address already in use` (predicted ✔) | `ss -tlnp`: the systemd uvicorn holds 8000 | `-p 8080:8000` (left = server, right = container) |
| Name still taken after a failed run | `docker ps -a` = `Created` (built, never started) | `docker rm webapp` |

**Proof the container answered:** `host` was `992e18410988` = the container ID (predicted ✔). The systemd app returns `ip-172-31-...`.
From the laptop, 8080 timed out: the security group drops it. Left closed on purpose.

`docker login` succeeding does not prove the daemon is running.

## 3. Incident: container OOM
**Symptom:** the second `/leak?mb=50` call gave curl `exit=52` (connected, no answer). After that, `exit=7` (could not connect).

| Step | Memory |
|---|---|
| Idle | 29 MB of the 128 MB limit (`-m 128m`) |
| Call 1 | ~80 MB, OK |
| Call 2 | needs 50 MB, 48 MB left → killed |

**Evidence**
- `docker ps -a` → `Exited (137)` = 128 + 9 = SIGKILL. Says *killed*, not *who*.
- `dmesg` → `Memory cgroup out of memory: Killed process ... (uvicorn)`
- `docker inspect` → `OOMKilled` `true`, exit code `137`

**Compared with Oct 30:** that line said `Out of memory`, because the whole server ran out. Today only the container hit its limit,
and the systemd app on 8000 kept answering.

## 4. Why it stayed dead
On Oct 30 systemd brought the app back (`Restart=on-failure`). Docker's default restart policy is `no`.

First retry with `--restart unless-stopped` still stayed dead, `restarts=0`. `docker inspect` showed the policy was `no`: the command
I actually ran didn't have the flag. After running the right one: `Up`, `restarts=1`.

- Options go **before** the image name. Anything after it runs as the command inside the container.
- Check what is live, not what I meant to run: `docker inspect webapp --format '{{.HostConfig.RestartPolicy.Name}}'`

## What gave it away
`docker inspect`: `OOMKilled=true` for the cause, and the restart policy for why it stayed down.

## A restart is recovery, not a fix
The leak is still there, and every restart drops the requests in progress. The fix is in the code.

**Is it really a leak?** Exit codes and restarts only show the app died. Look at memory over time:
- **Leak:** steady climb that doesn't drop with traffic; a saw blade once restarts begin.
- **Traffic spike:** rises and falls with load.
- **Limit too small:** flat, but always near the limit.

## How I'd detect it automatically next time
Alert on container restart count and on memory above ~80% of the limit. (Level 3)

## Next
1. Write the Ansible tasks that install and start Docker (done by hand twice now).
2. Multi-stage image build. Then Level 2 is finished.
