# SRE Lab

A hands-on lab for practicing SRE-level troubleshooting on real AWS infrastructure. Each level adds
one layer of real-world complexity. In every practice session you:

1. **Build** a known-good setup with Terraform.
2. **Break** it, using `chaos/chaos.sh` or by hand (SSH or the AWS console).
3. **Troubleshoot** it, with the `sre-troubleshooting` skill in Claude Code as your coach, and fix it.
4. **Check for drift** with `terraform plan`, which shows anything changed by hand in AWS.
5. **Write it up** in `journal/` from `journal/TEMPLATE.md`.
6. **Destroy** it with `terraform destroy`, so it costs almost nothing.

Nothing stays running between sessions. Every session starts from an empty AWS account and rebuilds
the lab, so the server's IP is different each time. The one exception is the Level 3 SLO run, which
stays up for 7 days and is destroyed at the end.

## The troubleshooting coach

`sre-troubleshooting` is a custom Claude Code skill built with the skill creator. It lives outside
this repo in `~/.claude/skills/sre-troubleshooting`: `SKILL.md` holds the diagnostic method, and
`references/` holds runbooks for Linux/EC2, the web/app layer, containers and Kubernetes, AWS
serverless, and incident response. Describe the symptom in Claude Code and it coaches you through
the diagnosis, so you run the commands and do the reasoning yourself.

## Roadmap

Each level adds one layer of infrastructure **and** one SRE practice to the same app.

To keep the timeline short, each level does its **core** only. Claude Code writes the setup (Terraform,
Compose files, dashboards), and you read it, run it, and do the breaking and troubleshooting yourself.

| Level | Adds | Core SRE practice | Hours | Weeks | Status |
|---|---|---|---|---|---|
| 0 | FastAPI app on one EC2 instance (default VPC), systemd, manual deploy | 3 or 4 chaos scenarios, `ss` and `strace`, drift check | 8 | 1–2 | Done (2026-11-12) |
| 1 | Ansible automates the Level 0 setup (runs from WSL) | Inventory generated from Terraform, SSM Session Manager instead of SSH | 5 | 2–3 | Done (2026-11-12) |
| 1.5 | Automation and Git | Branches and PRs, Python health-check script that restarts the service, log parser that counts 5xx per minute (pulled in from deferred 2026-11-17) | 9 | 3–4 | Done (2026-11-20): PRs #1-#4, health-check script + timer with retries (blip-tested), 5xx-per-minute parser (proved on chaos `s8`) |
| 2 | Docker + ECR | Multi-stage build, container memory limits. Break it: container OOM | 10 | 4–5 | Done (2027-01-02) (least-privilege IAM lab user, SSM Run As, CloudTrail trail and ABAC tag fences done; all 4 IAM AccessDenied drills done 2026-11-27; `ssm:StartSession` tag-scoped 2026-11-27; gt71 imported into Terraform + gt71 Run As 2026-11-30; Docker started 2026-12-01: first `app/Dockerfile`, runs locally in WSL; ECR push Dec 3, pull Dec 4; container on EC2, memory limit and container OOM done Dec 30; Docker install in Ansible and multi-stage build Jan 2) |
| 3 | Observability: Prometheus and Grafana | **SLOs:** golden-signals dashboard, one SLO, error budget, burn-rate alert with a runbook, k6 load test, spot failover | 24 | 6–9 | **← you are here** (not started) |
| 4 | Domain + TLS: Route 53, nginx, Let's Encrypt | Diagnosing 502 vs 504 | 6 | 10 | |
| 5 | CI/CD: build → push image → deploy (GitHub Actions) | OIDC to AWS (no stored keys), Terraform remote state, automatic rollback when the post-deploy health check fails | 14 | 11–13 | |
| 6 | Custom VPC, ALB, Auto Scaling group, RDS Postgres | RDS backup-and-restore drill (RTO/RPO), connection-pool exhaustion | 22 | 13–16 | |
| 7 | Kubernetes (k3s / kind) | Helm chart for the app, probes, HPA, Kubernetes troubleshooting. Runs alongside the 12-week Kubernetes course | 45 | 17–24 | |
| 8 | Serverless worker: SQS → Lambda | Dead-letter queue, retries | 6 | 25 | |
| 11 | Capstone: game day | Chaos on the whole system, blameless postmortem | 10 | 26–27 | |

Total: 156 hours with Kubernetes, 111 without. Those are estimates, and the schedule below adds 30% for
stalls.

**Deferred.** Add these back only if there's spare time or a target job asks for them:

| Level | Deferred items |
|---|---|
| 0 | Remaining chaos scenarios, inodes, file-descriptor limits, DNS, port already in use, `tcpdump`, explaining "what happens when I type a URL" with this app |
| 1 | `aws_ec2` dynamic inventory, roles and templates, a secret from SSM Parameter Store |
| 1.5 | Toil log (log parser moved into the core) |
| 2 | Image scanning (scan on push is on, results not read yet), CPU limits, exit code 139. Done: non-root user (2026-12-02), exit code 137 (2026-12-30) |
| 3 | Loki, CloudWatch alongside, a second SLO (availability and latency), a runbook for every alert |
| 4 | Certificate-expiry alert, DNS TTL issues |
| 5 | `terraform plan` on every PR |
| 6 | Multi-AZ, capacity test to find the saturation point, graceful degradation when the DB is down |
| 7 | PDB, kube-prometheus-stack, Argo CD (GitOps), EKS for one day |
| 8 | Idempotency, queue-backlog alarm |
| 9 | ECS Fargate: compare with Kubernetes |
| 10 | Distributed tracing with OpenTelemetry + Tempo or Jaeger: trace one slow request through ALB → app → RDS → SQS |
| 11 | AWS FIS on the whole system, incident roles, on-call simulation, least-privilege IAM (partly done: non-admin `sre-lab-operator` in `infra/access` 2026-11-21; ABAC tag fences on EC2 + `ModifyInstanceAttribute` hole closed 2026-11-23; `ssm:StartSession` tag-scoped 2026-11-27) and blast-radius review. **Admin bypass (found 2026-11-26):** move `account-guardrails` into an SCP (AWS Organizations) so admins are bound too; move gt71 off long-lived access keys to IAM Identity Center (SSO) with MFA and short sessions; CloudTrail alert on admin activity |

The lab stays on `t3.micro` for now, because the out-of-memory lessons need a 1 GiB box. Move to
`t3.small` on spot at Level 2 if Docker needs it, and `t3.medium` on spot from Level 3, when the monitoring stack needs 4 GiB. Avoid leaving costly resources
running (NAT gateway, EKS control plane, ALB).

## Schedule

1.5 hours, 5 days a week (7.5 hours a week), starting Monday 9 Nov 2026. The finish date is
**16 May 2027** with Kubernetes, or **21 Mar 2027** without it. The 30% allowance for stalls is already
included, so a few missed days don't move the end date.

| Month | Week | Dates | Work |
|---|---|---|---|
| **Nov** | 1 | Nov 9–15 | Level 0: chaos scenarios (3 or 4), drift check |
| | 2 | Nov 16–22 | Level 0: `ss`, `strace` (done early). Chaos `s9` (done Nov 13), `s10` (done Nov 16). Level 1: generated inventory (done early, Nov 12). Pulled forward: Level 1.5 health-check script + timer (done Nov 17), then script polish (`flush=True` done Nov 18, retry before restart done Nov 19, blip test Nov 20) and the 5xx-per-minute log parser (done Nov 20). **Level 1.5 done Nov 20** |
| | 3 | Nov 23–29 | Level 1: Session Manager (done, in use since Nov 9). Level 1.5: Git and PRs (done, 5 PRs by Nov 20). Start Level 2, a week early: first a least-privilege IAM lab user (`infra/access`, applied Nov 21), SSM Run As (one Linux user per person) and a CloudTrail trail, then **IAM AccessDenied drills** (see below), then Docker |
| **Dec** | 4 | Nov 30–Dec 6 | Level 2: Docker and ECR |
| | 5 | Dec 7–13 | Level 2: multi-stage build, memory limits, container OOM |
| | 6 | Dec 14–20 | Level 3: Prometheus, Grafana, golden-signals dashboard |
| | 7 | Dec 21–27 | Level 3: one SLO, burn-rate alert, build and test failover |
| | 8 | Dec 28–Jan 3 | Level 3: **7-day SLO run** on spot, with the k6 load test |
| **Jan** | 9 | Jan 4–10 | Level 3: review the error budget, runbook, journal |
| | 10 | Jan 11–17 | Level 4: domain, TLS, 502 vs 504 |
| | 11–12 | Jan 18–31 | Level 5: CI/CD, OIDC, remote state |
| **Feb** | 13 | Feb 1–7 | Level 5: automatic rollback. Level 6: custom VPC |
| | 14–16 | Feb 8–28 | Level 6: ALB, Auto Scaling, RDS restore drill, connection exhaustion |
| **Mar** | 17–21 | Mar 1–Apr 4 | Level 7: Kubernetes basics, Helm, probes |
| **Apr** | 22–24 | Apr 5–25 | Level 7: HPA, Kubernetes troubleshooting |
| | 25 | Apr 26–May 2 | Level 8: SQS, Lambda, dead-letter queue |
| **May** | 26–27 | May 3–16 | Level 11: game day and postmortem |

- **1 March is the Kubernetes decision point.** To skip it, move Level 8 to Mar 1–7 and the game day to Mar 8–21.
- **The SLO run needs 7 unbroken days.** If you're away for the load test, move it a week.
- **Away Dec 6–13 (changed 2026-12-01, was Dec 8–13).** Not squeezing Level 2 to fit: Dec 2–5 for the Docker fix, PR and ECR; memory limits and container OOM from Dec 14; Level 3 starts once Level 2 is done (the stall allowance covers the shift).

### IAM AccessDenied drills (Level 2 start)

Same loop as the Level 0 chaos, but for permissions. Claude quietly breaks one thing in the operator policy
(`infra/access`, applied as `gt71`), you run `infra/level0` as `sre-lab-operator`, it fails with AccessDenied,
and you find the cause from the error alone. Fix it, then `terraform plan` in `infra/access` must show no drift.

The lesson: when the action **is** in the policy and it's still denied, check the **Resource** pattern and the
**Condition**. A statement only counts when Action, Resource and Condition all match. Read the error's "because"
part: `no identity-based policy allows` (implicit deny) vs `with an explicit deny` (someone wrote a Deny).

Planned scenarios (don't read ahead of time): one Resource-pattern break, one Condition break, one explicit Deny,
and one where the denied action is a side effect you wouldn't expect from the Terraform resource.
All four done by 2026-11-27 (journal entries Nov 23, Nov 24, Nov 27).

### Review: so old lessons don't fade

Doing a drill once isn't enough; it fades within days. Spaced recall keeps it. Tracked in
[journal/REVIEW.md](journal/REVIEW.md), which Claude updates every session.

Refreshers are woven into normal sessions, never a separate block or "review day".

| What | When | Time |
|---|---|---|
| **Hook question:** a Docker step touches an old lesson (e.g. container OOM ↔ the Oct 30 OOM), so the refresher is asked right there, from memory first | During the work | ~2 min |
| **Peppered quiz:** any due item, asked at natural pauses (waits for `apply`, `docker build`, Ansible, between steps) | Throughout the session | ~2 min each |
| **Docker twin re-break:** Claude quietly breaks the Docker version of an old lesson; ticket only, no hints, timed | Every 3rd session (server up) | 10–15 min |
| **Explain-back:** today's lesson in 3–4 sentences | End of every session | 2 min |

At most 2–3 refreshers per session; anything due that doesn't fit rolls over to the next one.
Right and quick → the item comes back later (3 days → 1 week → 3 weeks → 6 weeks). Wrong or slow → 3 days.
The pool: all chaos scenarios, incidents and drills in `journal/`. Fix times go in REVIEW.md, which also gives
interview material ("diagnosed it from the error alone in N minutes").

### Ongoing tracks (paused during the schedule, apart from interview stories)

Pausing them gives the levels the full 7.5 hours a week. Resuming at about 1 hour a week from March
adds about 1.5 weeks.

- **Scripting:** practical Python and Bash (log parsing, health checks, automating a manual task). Asked almost everywhere.
- **Coding (DSA):** easy-to-medium problems in Python. Only needed when targeting big tech or large product companies.
- **System design:** a highly available web app, a URL shortener, handling traffic spikes. Use the Level 6 setup as the worked answer.
- **SQL basics:** queries, indexes, diagnosing a slow query (practise on RDS from Level 6).
- **Interview stories:** each month, turn two `journal/` entries into STAR answers.

## Layout

```
app/        the web app (with break endpoints: /cpu /leak /slow /error)
deploy/     systemd unit file
infra/      Terraform, one folder per level
ansible/    inventory and playbook that automate the deploy (Level 1)
chaos/      break scripts. Try not to read them before using them
scripts/    health check (run by a systemd timer) and the 5xx-per-minute log parser (Level 1.5)
journal/    your incident write-ups, plus CHEATSHEET.md (troubleshooting steps for one server)
```

---

# Level 0: one web app on one EC2 instance

**What gets created:** a security group (SSH and port 8000 open to *your IP only*), an IAM role
for SSM, an SSH key pair, and one `t3.micro` instance with Amazon Linux 2023 in the default VPC.
The AWS Budgets alerts stay in place permanently, outside this build: they live in `infra/budget/`
(its own Terraform folder and state, never destroyed). `sre-lab-monthly` watches the whole account ($10);
`sre-lab-project` counts only resources tagged `Project = sre-lab` ($5), so you can see what the lab itself costs.

**Cost:** about $0.015/hour while running (instance + public IPv4 + 8 GB disk), so roughly
$0.10 for an evening's practice. Free-tier credits may cover it. `terraform destroy` when you're done.

### Step 1: Prerequisites (once)

Run these in PowerShell:

```powershell
aws sts get-caller-identity          # which AWS identity am I? It needs EC2, IAM and Budgets permissions
ssh-keygen -t ed25519 -f $HOME\.ssh\sre-lab -C "sre-lab"    # creates sre-lab and sre-lab.pub
curl.exe -s https://checkip.amazonaws.com                   # your public IP for my_ip
```

> Tip: use a dedicated IAM user or profile for the lab rather than one made for another purpose.
> Set `aws_profile` in tfvars if you do.

### Step 2: Build

```powershell
cd "E:\SRE Troubleshooting\infra\level0"
copy terraform.tfvars.example terraform.tfvars    # then edit: my_ip, budget_email
terraform init       # downloads the AWS provider
terraform plan       # READ this. What will be created? Anything unexpected?
terraform apply      # type 'yes'
terraform output     # IP, ssh command, app URL
```

### Step 3: Deploy by hand (deliberately manual)

Copy the files up (PowerShell, from the repo root):

```powershell
cd "E:\SRE Troubleshooting"
$IP = terraform -chdir=infra/level0 output -raw public_ip
scp -i $HOME\.ssh\sre-lab -r app deploy chaos ec2-user@${IP}:/tmp/
ssh -i $HOME\.ssh\sre-lab ec2-user@$IP
```

On the instance:

```bash
# 1. Runtime + a dedicated, unprivileged user for the app
sudo dnf install -y python3-pip
sudo useradd --system --no-create-home --shell /sbin/nologin webapp

# 2. App code + its own virtualenv in /opt/webapp
sudo mkdir -p /opt/webapp/data
sudo cp /tmp/app/* /opt/webapp/
sudo python3 -m venv /opt/webapp/venv
sudo /opt/webapp/venv/bin/pip install -r /opt/webapp/requirements.txt
sudo chown -R webapp:webapp /opt/webapp

# 3. Run it as a systemd service
sudo cp /tmp/deploy/webapp.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now webapp
systemctl status webapp

# 4. Verify from inside, then keep the chaos script handy
curl -s localhost:8000/health
cp /tmp/chaos/chaos.sh ~/ && chmod +x ~/chaos.sh
```

Verify from your laptop (from outside, as a user would):

```powershell
curl.exe -s http://${IP}:8000/
curl.exe -s http://${IP}:8000/health
```

Seeing JSON from both means Level 0 is working.

### Step 4: Warm-up with the break endpoints

Open a second SSH window running `top`, then hit these from your laptop and watch what happens:

```powershell
curl.exe -s "http://${IP}:8000/cpu?seconds=30"   # CPU: watch top
curl.exe -s "http://${IP}:8000/slow?seconds=8"   # latency: time it with curl -w
curl.exe -s "http://${IP}:8000/error"            # 500: find the stack trace with journalctl -u webapp
curl.exe -s "http://${IP}:8000/leak?mb=200"      # memory: repeat 4-5 times, then check dmesg
```

### Step 5: Practice incidents

On the instance:

```bash
sudo ~/chaos.sh break      # breaks something at random and doesn't say what
```

Then troubleshoot. Start from your laptop (`curl` the app) and work inward. In Claude Code,
describe the symptom ("my app on EC2 returns connection refused") and the skill will coach you.
Stuck after 20 minutes? Run `sudo ~/chaos.sh reveal`. Once fixed, run `sudo ~/chaos.sh restore`
to reset, then write it up in `journal/`.

There are 7 scenarios. Also try a **console break**: delete the port-8000 rule from the security
group in the AWS console, troubleshoot the timeout, then run `terraform plan` and see Terraform
detect the drift. `terraform apply` puts the rule back.

### Step 6: Destroy (at the end of every session)

```powershell
cd "E:\SRE Troubleshooting\infra\level0"
terraform destroy
```

This doesn't touch the budget alerts. They're managed from `infra/budget/`, a separate Terraform folder with its
own state. **Never run `terraform destroy` there.**

### Level 0 done when…

- [x] You deployed the app by hand and can explain each step
- [x] You solved 3 or 4 chaos scenarios (journal entry for each: OOM kill, bad ExecStart, stopped service, `s8` permission denied)
- [x] You used `ss` and `strace` to diagnose a problem
- [x] You fixed a console-made change and saw Terraform detect the drift
- [x] You can explain: connection refused vs. timeout, `free` vs `available`, what exit `203/EXEC` means

---

# Level 1: Ansible automates the deploy

The playbook `ansible/webapp.yml` does the same work as Level 0, Step 3, so a fresh server is ready
with one command. Ansible has no native Windows control node, so it runs from WSL (Ubuntu 24.04).

### Step 1: WSL setup (once, already done)

In WSL, install Ansible and copy your SSH key in. Replace `<you>` with your Windows username:

```bash
sudo apt install -y ansible
mkdir -p ~/.ssh
cp /mnt/c/Users/<you>/.ssh/sre-lab ~/.ssh/sre-lab
chmod 600 ~/.ssh/sre-lab     # ssh refuses a private key that others can read
```

### Step 2: Start of every session

Rebuild the lab and print the new IP (PowerShell):

```powershell
cd "E:\SRE Troubleshooting\infra\level0"
terraform apply
$IP = terraform output -raw public_ip
$IP
```

`terraform apply` also writes `ansible/inventory.ini` with that IP (see `infra/level0/inventory.tf`),
and `terraform destroy` deletes it. Don't edit it by hand. Then deploy from WSL:

```bash
cd "/mnt/e/SRE Troubleshooting/ansible"
ansible-playbook -i inventory.ini webapp.yml
```

The new server has an unknown SSH host key, so type `yes` if Ansible asks. Then confirm from your
laptop with `curl.exe -s http://${IP}:8000/health`.

### Step 3: See what Ansible gives you

- Run the playbook on a fresh server: tasks report `changed`. Run it again: `changed=0`. This is idempotence.
- Stop the service by hand, then run the playbook: only the task that starts it changes, and the app is back.
- Change the app code, then run the playbook: only the copy task and the restart handler should change.

Then practice incidents as in Level 0, Step 5, and run `terraform destroy` when you finish.

### Level 1 done when…

- [x] The playbook deploys a fresh server with one command
- [x] A second run reports `changed=0`
- [x] A hand-made change (stopped service) is repaired by rerunning the playbook
- [x] A code change triggers only the copy task and the restart handler
- [x] The inventory is generated from Terraform, so the IP no longer needs editing by hand
- [x] You can reach the server through SSM Session Manager instead of SSH

---

# Level 1.5: automation and Git

Small scripts that do an on-call engineer's first jobs, and every change through a branch and a pull request.

- **Health check** (`scripts/healthcheck.py`): asks `/health` up to 3 times, 2 s apart, and restarts the app only
  if all 3 fail. `deploy/healthcheck.timer` runs it every minute. Read its log with `journalctl -u healthcheck`.
- **5xx parser** (`scripts/parse5xx.py`): counts failed requests out of all requests, per minute.
  On the server: `sudo journalctl -u webapp --no-pager | python3 /usr/local/bin/parse5xx.py`.
  To test on the laptop, use WSL (PowerShell's pipe adds a BOM): `cat scripts/sample-webapp.log | python3 scripts/parse5xx.py`.

Ansible installs both. The health check is liveness only: during chaos `s8` it stayed happy while every request
to `/` failed, and only the parser showed the outage.

### Level 1.5 done when…

- [x] Changes go through a branch and a PR to `main` (PRs #1-#5)
- [x] A script finds the app down and restarts it, on a timer, with its output in journald
- [x] A short blip (one failed check, then healthy) does **not** cause a restart
- [x] A parser shows when 5xx errors started and stopped during a real break (`s8`: `10:25 5xx=12 total=12`)

---

# Level 3 plan: failover for spot reclaim

Planned, not built yet. It will live in `infra/level3` and depends on the Docker image from Level 2.

The 7-day SLO run uses a `t3.medium` spot server, which AWS can take back with a 2-minute warning. This
design replaces the server automatically. It isn't a hot standby, so expect an outage of roughly 5 minutes.

| Problem on reclaim | Fix |
|---|---|
| Server is gone | Auto Scaling group with min, max and desired all set to 1, spot only |
| No spot capacity for that type | Allow `t3.medium` and `t3a.medium`, both 4 GiB |
| Metrics are lost | Separate 20 GB EBS disk for Prometheus, reattached on each boot |
| IP address changes | Elastic IP, reattached on each boot |
| Nobody at the laptop to set it up | Startup script installs Docker, attaches the disk and IP, and starts the stack |
| 2-minute warning is wasted | Small timer checks for the notice and shuts the stack down cleanly |
| You don't find out | EventBridge rule sends an email on the interruption warning |

The instance role gets permission to attach only that tagged disk and IP.

**Limits**
- The EBS disk lives in one Availability Zone, so the group stays in that zone. If the zone has no spot
  capacity for either type, the lab waits until you move it.
- Prometheus goes down with the server, so count missing scrapes as downtime. A reclaim uses about 10%
  of a 50-minute error budget (99.5% over 7 days).

**Cost for the 7 days:** about $3.90 at Nov 2026 us-east-1 prices. With the spot price capped at the
on-demand rate, the worst case is about $8.40, inside the $10 monthly budget.

**Testing**
1. Terminate the server by hand and confirm the replacement comes back with its metrics and IP.
2. Run one real interruption through AWS Fault Injection Service to test the 2-minute warning.
3. Write both up in `journal/`.
