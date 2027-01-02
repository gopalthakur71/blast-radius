# Docker setup in Ansible, multi-stage build. Level 2 done, 2027-01-02

**Result:** a fresh server now gets Docker from the playbook, and the lab image is built in two stages.
**Time:** 12:49-14:36 (107 min). Server destroyed, `terraform state list` empty, AWS checked.

## 1. Docker in Ansible
Two tasks, because they are two jobs: a package is installed or not, a service is running or not.

| By hand on Dec 30 | In `webapp.yml` |
|---|---|
| `dnf install docker` | `ansible.builtin.dnf`, `state: present` |
| `systemctl enable --now docker` | `ansible.builtin.systemd_service`, `state: started` (now) + `enabled: true` (at boot) |

**How to pick a module:** what would I type by hand? Then find the module that does that job.
- `copy`: a file from my laptop. `file`: folders, owner, mode on the server. `dnf`: system packages. `pip`: Python packages.
- `daemon_reload` is not about the Docker daemon. It makes systemd re-read unit files, needed when **I** change one.

**My mistakes:** first put both jobs in one `dnf` task, then wrote `state: Install pip`. `--syntax-check` passed even with that: it
checks the structure of the file, not the values.

**Proof**
| Run | ok | changed |
|---|---|---|
| First, fresh server | 25 | 21 |
| Second, same server | 24 | 0 (predicted ✔) |

Why 24 and not 25: the handler `Restart webapp` runs only when a task that notifies it changed something.

## 2. Incident: Ansible `UNREACHABLE`
**Symptom:** SSH to port 22 timed out on a new, running server.

- Timeout = packets dropped, so I looked at the security group and not at the server.
- My current IP and the IP in the live rules differed in the **third** number. I had changed only the last one in `terraform.tfvars`.
- Next `terraform apply` said **No changes**: the file still had the wrong number. "No changes" means AWS matches the code, not that the code is right.
- After the real fix: `0 to add, 2 to change, 0 to destroy`. I predicted 2 to add.

**Why the group itself didn't change:** the group and its rules are separate resources, and `my_ip` is used only in the two rules.

## 3. Multi-stage build
More than one `FROM`. Only the last stage becomes the image.

- **Stage 1 (`AS build`):** `pip install --prefix=/install`. Needs only Python and `requirements.txt`.
- **Stage 2:** clean image, `COPY --from=build /install /usr/local`, then user, data folder, `main.py`, `CMD`.

| | One stage | Two stages |
|---|---|---|
| Image | 213 MB | 200 MB |
| Packages layer | 26.9 MB | 17.3 MB |

Both have the same 13 packages. Part of the saving is 309 cache files (3.9 MB) that pip writes for itself when it runs.

**The saving is small because this app has no compile step.** It is large when the build needs heavy tools (Go, Java).

**Proof it works:** `/health` gave 200, but any uvicorn would. `host` in the reply from `/` = the container ID, so this container answered.
`docker exec multi id` = `webapp`, not root.

## Good to remember
- `latest` is only a tag name, not "newest". My new build was `webapp:multi`, so `docker history webapp:latest` still showed the December image.
- A build can succeed and the app still fail: `CMD` runs at `docker run`. Without the `COPY --from=build` line, the **run** would fail.
- `path "./app" not found` = wrong folder. `./` starts from where I am: `pwd` first.
- `.gitignore` blocks files, not information. My tfvars was never pushed, but old home IPs got in through pasted output. Mask them in journals.

## What I'd say in an interview
"A multi-stage build has more than one `FROM`, and only the last stage becomes the image. Stage 1 installs the packages, stage 2 starts
clean and copies in just those. Mine went from 213 to 200 MB, because there is no compile step. With Go or Java it would be much bigger."

## Next
1. Push the two-stage image to ECR with a new commit-ID tag (not done: today's image was tested on the laptop only).
2. Level 3: Prometheus and Grafana.
