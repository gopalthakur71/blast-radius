# Docker start: first image of the lab app, 5 build/run failures. Level 2, 2026-12-01

**Scenario:** first day of Docker. Installed Docker Engine in WSL, learned images vs containers on
`hello-world` and `nginx`, then wrote `app/Dockerfile` for the lab app myself and fixed it from Docker's own errors.
**Time:** Dec 1 12:08-13:27, 14:10-14:44, 14:57-15:46 (162 min); Dec 2 12:37-13:52 (75 min). **Status:** #6 fixed; buildx, PR, ECR next.

## Setup
- Docker Engine from Ubuntu's `docker.io` package **inside WSL**, not Docker Desktop: same Docker as a Linux
  server, systemd starts `dockerd` (WSL already runs systemd: `ps -p 1 -o comm=` → `systemd`).
- Docker Desktop is installed on Windows too. Its WSL integration is **off** for Ubuntu and must stay off,
  or `docker` in WSL may talk to Desktop's engine instead.
- `docker build` warns "legacy builder is deprecated": `docker.io` ships without BuildKit. Install `docker-buildx` later.

## What I learned on hello-world and nginx
- Image = read-only template (program + everything it needs). Container = one run of it, with its own
  writable layer. A stopped container still exists until `docker rm`.
- `docker ps` = running only, `docker ps -a` = all. `docker rm` removes a container, `docker rmi` an image.
  `U` in `docker images` EXTRA = image in use by a container.
- `Exited (0)`: the number in brackets is the **exit code**, not seconds. 0 = success.
- `docker run -d --name web -p 8080:80 nginx`: `-d` background, `-p host:container` = port forwarding.
  Pull = one line per **layer**.
- `docker logs` = `journalctl -u` for a container. Browser visit = `GET /` + `GET /favicon.ico` (404, error log
  `(2: No such file or directory)` = ENOENT). `curl -I` sends `HEAD`.
- Bridge network: host side `172.17.0.1` (what nginx logs as the client), container `172.17.0.2`
  (`docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' web`).
- `docker stop` = SIGTERM, wait 10 s, then SIGKILL. Clean stop → `0`; SIGKILL → `137` (128 + 9), which is also
  what a container OOM kill shows. `docker rm -f` = SIGKILL straight away.
- `COPY` vs `ADD`: `ADD` also unpacks a **local** tar archive (not zip) and can download a URL (not unpacked).
  Use `COPY`; download with `RUN curl ...` and clean up in the same step.

## The Dockerfile (current)
```dockerfile
FROM python:3.12-slim
RUN useradd --system webapp
WORKDIR /opt/webapp
RUN mkdir /opt/webapp/data && chown webapp:webapp /opt/webapp/data
COPY requirements.txt .
RUN pip install --no-cache-dir  -r requirements.txt
ENV PORT=8000 APP_VERSION=0.1.0 DATA_DIR=/opt/webapp/data
COPY main.py .
USER webapp
CMD ["uvicorn","main:app","--host","0.0.0.0","--port","8000"]
```
Mapped from `deploy/webapp.service`: Python on the AMI → `FROM`, `WorkingDirectory` → `WORKDIR`,
`Environment=` → `ENV`, `ExecStart` → `CMD`, `User=` → `useradd` + `USER`. `Restart=` is not in the image
(it's a `docker run --restart` option).

## Failures, in order (each found from Docker's own output)
| # | Symptom | Cause | Lesson |
|---|---|---|---|
| 1 | build: `python:3.12_slim` not found | tag typo | tags match exactly (like `uvicron` on Nov 9) |
| 2 | build OK, container `Exited (2)`; `docker logs`: `Got unexpected extra argument (8000)` | `CMD` had a bare `8000`, no `--host`/`--port` | `CMD` runs at `docker run`, not at build: a green build ≠ a working app. Exit 2 = program started and refused its arguments (127 = not found, the Docker 203/EXEC) |
| 3 | `curl`: `connection reset by peer`, a second later fine | curl ran before uvicorn was listening | `run -d` returns when the container **starts**, not when the app is **ready** (readiness, the Nov 20 blip) |
| 4 | build: "unable to find user webapp: no matching entries in passwd file" | `USER` before `useradd` | Dockerfile runs top to bottom; `/etc/passwd` = user list (no password needed for a system user) |
| 5 | build: pip `[Errno 13] Permission denied: '/home/webapp'` | `USER` too early, so pip ran as webapp (no home dir from `--system`) | install as root, switch `USER` just before `CMD` |
| 6 | `curl` → 500; `docker logs`: `PermissionError: [Errno 13] Permission denied: '/opt/webapp/data'` at `main.py` line 26 (`mkdir`) | **Fixed Dec 2.** `WORKDIR` and `COPY` ran as root, so `/opt/webapp` was `root root rwxr-xr-x`; app runs as webapp = "others", no write | the `s8` lesson in a container; see Dec 2 below |

Also caught: the first `curl` after a rebuild answered from the **old** container (`host` = old ID), because I
hadn't replaced it. Check `host` before trusting a test.

## Layer cache
- Each instruction = one layer; Docker reuses it if nothing it depends on changed.
- Once one step changes, **every step below it rebuilds**. `ENV` right after `WORKDIR` would reinstall all
  packages on every version bump → moved below `pip install`.
- Rule: rarely-changing high (`useradd`, requirements + pip), often-changing low (`ENV`, `main.py`), `USER` last.

## `--host 0.0.0.0` vs `127.0.0.1`
Inside the container `127.0.0.1` is the container itself; forwarded traffic arrives on `172.17.0.2`. `0.0.0.0` =
listen on every interface **of the container**. It doesn't open anything to the internet: `-p` connects the host
to the container, and on EC2 the security group decides who reaches the host.

## After the lab: plan change and a VPC check (not counted as practice time)
- **Away Dec 6-13**, back for practice on Dec 14. Dec 2-5 = 4 sessions. I chose **not to squeeze** the rest of
  Level 2 into them: fix #6, `.dockerignore`, PR, ECR (multi-stage if time) before I leave; memory limits +
  container OOM from Dec 14; Level 3 starts after that. Roadmap order unchanged.
- **VPC quiz (rusty, not missing):**
  - Q1 "IGW attached, public IP, still unreachable": I asked public vs private first (good move) and named SG +
    NACL. Missed: **the route table** (`0.0.0.0/0 → igw` is what makes a subnet public; the IGW attaches to the
    **VPC**, not a subnet) and the on-host check (app on `0.0.0.0`, OS firewall: today's Docker lesson again).
    A NAT gateway gives a private subnet **outbound** only; inbound needs an ALB or bastion in a public subnet.
  - Q2 "SG + NACL allow 80 in, still times out": I repeated the question. Answer: **NACL is stateless**, so the
    reply needs an **outbound** rule for ephemeral ports `1024-65535`; and rules match lowest number first (a
    deny at 90 beats an allow at 100). SG is stateful (reply allowed automatically). Timeout = silent drop.
  - Interview habit: "I'm not sure, but I'd check X" beats restating the setup.
  - Words: ALB = **Application** Load Balancer. Supabase = managed Postgres on AWS, **not** RDS.
- **Career check:** mapped two India-remote listings (Mactores AWS DevOps Associate, Miratech DevOps Engineer)
  against the lab. Every shared gap (CI/CD, monitoring, Lambda/EventBridge) is already on the roadmap (Levels 3,
  5, 8); the repeated gap is **Python**. Off-roadmap asks (CloudFormation, Java/Maven, Amazon Connect) skipped.

## What I'd say in an interview
"A subnet is public because its route table sends `0.0.0.0/0` to the VPC's internet gateway. If an instance with
a public IP is unreachable, I check the route table, then the security group, then the NACL, remembering NACLs are
stateless so the return traffic needs outbound ephemeral ports, then whether the app listens on `0.0.0.0`."

## Dec 2: proving and fixing #6
- Container was `Exited (0) 20 hours ago`: clean stop when WSL shut down; no `--restart` policy, so it stayed down.
  Two leftover containers (`Exited (1)`, `Created`) = temporary containers from yesterday's failed `RUN` steps
  (legacy builder). `docker container prune` removes stopped containers only.
- **Proof:** `docker exec webapp id` → `uid=999(webapp) gid=999(webapp) groups=999(webapp)`
  (`gid` = primary group, new files get it; `groups` = all groups; < 1000 = system user).
  `docker exec webapp ls -ld /opt/webapp` → `drwxr-xr-x root root`: the build runs as root until `USER`, so
  `WORKDIR` and `COPY` made root-owned things. webapp = "others" = `r-x`, no write → `mkdir data` fails.
- **Fix:** `RUN mkdir /opt/webapp/data && chown webapp:webapp /opt/webapp/data` after `useradd`, before `USER`,
  above pip (stays cached). Only `data` belongs to webapp; code stays root so a compromised app can't rewrite it.
  `&&` = run the next command only if the previous one succeeded.
- **Check:** rebuilt (steps 2-3 cached, `mkdir` down rebuilt, predicted ✔), replaced the container, `curl /` →
  answer with `host` = new container ID, `version 0.1.0`; `visits.log` owned `webapp webapp`. File time `08:11` =
  UTC (containers default to UTC).
- One owner user + one owner group per file. A file keeps its own owner inside someone else's folder. Folder `w`
  = create/delete/rename inside; file `w` = change contents.
- `docker run ... --name webapp ... webapp`: `--name` = the container's name, last word = the image.
- **`.dockerignore`** (`__pycache__`, `.env`): the build context (whole folder) is sent to Docker before any step.
  A secret only leaks into the image if something copies it (`COPY . .`), but then it stays in that layer even if
  a later step deletes it. Context 12.29 kB → ~7 kB; all steps still cached (`COPY` checks the copied files only).
- Why not root: if the app is broken into, the attacker gets the app's user. Not about logins.

## Dec 2 pm: BuildKit
- BuildKit = Docker's newer build engine (from the `docker-buildx` package). Predicted the "legacy builder"
  warning would go away ✔.
- First BuildKit build: **no `CACHED` at all**, 11.8 s. Nothing was deleted: BuildKit keeps **its own cache**,
  separate from the legacy builder's. Second build: all 7 steps `CACHED`, 0.6 s (predicted ✔).
- BuildKit numbers only the steps that change files (`FROM`, `RUN`, `COPY`, `WORKDIR`): 7 instead of 10.
  `ENV`, `USER`, `CMD` are image settings, applied at the end.
- Same `exporting config sha256:7534883c...` on both builds = same image ID. The attestation digest changes
  every build (it records build info).
- Interview line: "I order a Dockerfile from least to most frequently changing, so a code edit only rebuilds the
  last layer instead of reinstalling every package." (Quiz: first said moving `COPY main.py` up would error. It
  wouldn't: nothing runs `main.py` at build time.)

## Next
1. ~~`docker-buildx` installed after the session (Dec 2, off the clock). Rebuild with BuildKit, compare the output.~~ Done Dec 2 pm.
2. Commit + PR `docker-basics` (Dockerfile, `.dockerignore`, journal).
3. ECR push (Dec 3-5), multi-stage if time. Memory limits + container OOM from Dec 14.
