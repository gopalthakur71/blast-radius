# Troubleshooting cheat sheet: one Linux server running a web app

Work top to bottom. Stop when you find where it breaks.

> **Seen this error before? Search the journal before Google.** In VS Code, Ctrl+Shift+F in `journal/`
> for the exact error text (e.g. `203/EXEC`, `EACCES`, `Connection refused`). Your own notes say what
> it meant **on this system** and what fixed it. Google only if the journal has nothing.

> **Check the prompt before every command.** `PS E:\...>` = laptop PowerShell, `root@Gopal-Pc` = laptop WSL,
> `ec2-user@ip-...` or `sh-5.2$` = the server. `localhost` means *this* machine. In PowerShell, `curl` is
> `Invoke-WebRequest` (asks for `Uri:`): use `curl.exe`.

> **Before every rebuild: check your home IP.** `curl.exe https://checkip.amazonaws.com` (from PowerShell).
> Compare with `my_ip` in `infra/level0/terraform.tfvars` (it needs `/32` on the end). Changed? Edit it first,
> or SSH/curl to the server will time out (security group drops you). Editing tfvars changes nothing until
> `terraform apply`. "Apply complete" = did what the file said, not that the file was right: re-check `checkip`.

## 1. See the symptom yourself (what does the user see?)
```bash
curl -i http://<ip>:8000/health
```
- `200 OK`: the app works from here. The problem is somewhere else (other URL, other users).
- `500`: the app is running but crashing on this request. Go to step 4 (logs).
- `Connection refused`: nothing is listening on that port. Go to step 2.
- Hangs, then times out: something is blocking the path (security group, firewall). Go to step 2.

## 2. Is the app running and listening?
```bash
systemctl status webapp     # is the service running? when did it last start?
sudo ss -tlnp               # which ports are open, and which program owns each one
```
- `ss` letters: **t**cp, **l**istening, **n**umbers not names, **p**rogram.
- `0.0.0.0:8000 uvicorn`: listening for everyone. If `curl` from your laptop still fails, check the security group.
- `127.0.0.1:8000`: only reachable from the server itself.
- Port 8000 is missing: the app is down. Go to step 4.
- "active (running)" does NOT mean it works. Always confirm with `curl`.

## 3. Is the machine out of something?
```bash
free -h        # memory: look at the "available" column, not "free"
df -h          # disk: anything at 100% breaks writes and logs
uptime         # load average: compare it with the number of CPUs (nproc)
ps aux --sort=-rss | head    # biggest memory users. RSS is real RAM, in KiB!
```
- Judge memory by **RSS** (really in use), not VSZ (only promised).

## 4. Read the logs (why did it fail?)
```bash
journalctl -u webapp -n 50 --no-pager     # last 50 lines from the app
journalctl -u webapp --since "10 min ago"
dmesg -T | grep -i -E 'out of memory|killed'   # kernel log: OOM kills show up here
```
- Read the **first** error, not the last one. Later errors are often side effects.
- In a stack trace, the bottom line is the error. The first frame that mentions your own file is where to look.
- `status=9/KILL` + `oom-kill` in journalctl means the kernel killed the app for using too much memory.
- No log line at all for your request means it never reached the app. Look upstream (network, port, security group).
- **Check the unit name** on each line. `healthcheck.service: Deactivated successfully` = a oneshot finished, not an outage.
  Each unit tells half the story: `-u healthcheck` (when it noticed) + `-u webapp` (when it really stopped/started).
- `--since "09:53"` (fixed time) beats `--since "2 min ago"` (window moves). Server time is **UTC** = IST - 5:30.
- All lines from one run share the **same timestamp**? The script's output is buffered. Python: `print(..., flush=True)`.

### `status=203/EXEC`: systemd couldn't launch the program in `ExecStart=`
The app's code never ran, so there are no app logs. Read **systemd's** error in `journalctl -u webapp`, then:

| Cause | journalctl says | Check |
|---|---|---|
| File doesn't exist (typo, wrong path) | `Failed to locate executable` | `systemctl cat webapp` vs `ls -l <path>` |
| File isn't executable | `Permission denied` | `ls -l <path>`: no `x` → `chmod +x` |
| Script's `#!` names a missing interpreter | `No such file or directory` **although the file exists** | `head -1 <path>`, then `ls -l` the interpreter |
| Service `User=` can't reach a folder on the path | `Permission denied` | `namei -l <path>` (permissions of every folder) |
| Disk mounted `noexec` | `Permission denied` | `mount \| grep noexec` |

After editing the unit file: `sudo systemctl daemon-reload`, or systemd keeps running the old copy.
Other systemd codes seen in the lab: `200/CHDIR` = can't enter `WorkingDirectory=`.

## 5. Fix, then confirm from the user's side
```bash
curl -i http://<ip>:8000/health     # same command as step 1
systemctl show webapp -p NRestarts  # how many times systemd has restarted it
```
- After a deploy, check that the new code really landed (`grep` the file on the server) and that the PID changed.

## Healthy but drifted? (health checks can't see config drift)
A running app can look fine while its files are wrong (e.g. uvicorn lost `x`): it only fails at the next start.
```bash
ansible-playbook -i inventory.ini webapp.yml --check --diff   # LOOK: what would change, touches nothing
ansible-playbook -i inventory.ini webapp.yml --diff           # DO: fix it, show old vs new
```
- `--check` turns changes off. `--diff` only adds detail. They are separate switches.
- `changed` **with a diff** = real drift. `changed` **with no diff** may be noise (pip with a requirements file always says changed in check mode).
- `'dict object' has no attribute 'status'` in check mode: `uri` skipped the request, so the registered result has no `status`. Not an outage.
- Tasks fix state; handlers (restart) make the app pick it up. A restart alone never fixes a file.

## WSL and `E:` file permissions
Files on `/mnt/e` (Windows NTFS) show as `rwxrwxrwx root root` in WSL. Terraform's `file_permission` does nothing when
Terraform runs on Windows. Ansible ignores `ansible.cfg` in a world-writable folder.

## Exit codes: curl and containers (Dec 30)
| Code | From | Means | Check next |
|---|---|---|---|
| 0 | curl | Got an answer (even a 500 is an answer) | the status code: `curl -i` |
| 7 | curl | Could not connect: nothing is listening (refused) | `docker ps -a`, `ss -tlnp` |
| 28 | curl | Timed out: no reply at all | security group |
| 52 | curl | Connected, then closed with no answer: the app died mid-request | `docker ps -a`, `dmesg` |
| 137 | container | 128 + 9 = SIGKILL. Says *killed*, not *who* | the two commands below |

- Was it OOM? `sudo dmesg | grep -i "out of memory"` and
  `sudo docker inspect webapp --format '{{.State.OOMKilled}} {{.State.ExitCode}}'`
- `Memory cgroup out of memory` = the container hit its own `-m` limit. Plain `Out of memory` = the whole server ran out.
- `anon-rss` = real RAM holding the app's data. A leak shows up here.
- Leak or not? Graph memory over time: steady climb = leak, up and down with traffic = spike, flat near the limit = limit too small.
- Stayed dead? `sudo docker inspect webapp --format '{{.HostConfig.RestartPolicy.Name}}'` (default `no`). A restart is recovery, not a fix.
- `docker run [options] IMAGE [command]`: options go **before** the image.
- After every `terraform destroy`: `terraform state list` must print nothing.

## Ansible: which module? (Jan 2)
Ask: what would I type by hand?
| Job | Module |
|---|---|
| File from my laptop to the server | `copy` |
| Folder, owner or mode on the server | `file` |
| System package | `dnf` (Amazon Linux), `apt` (Ubuntu) |
| Python package | `pip` |
| Service: running now / at boot | `systemd_service`: `state: started` / `enabled: true` |

- `UNREACHABLE` + timeout: compare `curl.exe https://checkip.amazonaws.com` with **every** number of `my_ip`.
- `No changes` after an edit: did the file really change? `Select-String my_ip terraform.tfvars`

## Docker images (Jan 2)
- `docker history webapp:<tag>`: size of each layer. `latest` is only a name, not "newest".
- Build OK does not mean the app starts: `CMD` runs at `docker run`.

## AWS AccessDenied: reading the error
```
User: <WHO> is not authorized to perform: <ACTION> on resource: <WHAT> because <WHY>
```
- **Who:** check it first. Is it the identity you expected? (`aws sts get-caller-identity`, `--profile`)
- **`get-caller-identity` shows who the CLI is, not who Terraform is.** A `profile =` in the provider (level0:
  `aws_profile = "gt"` in `terraform.tfvars`) beats `$env:AWS_PROFILE`. Operator runs need
  `-var aws_profile=sre-lab-operator`. Proof of who really made a call: CloudTrail `Username`.
- `$env:AWS_PROFILE` lives in **one window only**. A new PowerShell window starts as `gt` again.
- **Action:** the exact permission name to look for in the policy.
- **Why:** `no identity-based policy allows` = implicit deny (nothing said Allow).
  `with an explicit deny in ...` = someone wrote a `Deny`, which beats any Allow.
- **The action IS in the policy and it's still denied?** Don't add it again. Check the statement's
  **Resource** pattern and **Condition**. A statement counts only if Action, Resource and Condition all match.
- Same error text can have different causes. The error says *what*; only the policy says *why*.
- Where does a user's power come from? `list-attached-user-policies`, `list-user-policies` (inline),
  `list-groups-for-user` → `list-attached-group-policies`.
- SSM landed you as the wrong Linux user? `aws ssm describe-sessions --state Active` → `Owner` = who started it.
- **Creating a role takes `iam:CreateRole`; giving a role to a service takes `iam:PassRole`.** PassRole is checked
  silently whenever you pick a role in a console dropdown (EC2 instance profile, Lambda execution role). On `*` it
  is an escalation path: any powerful role that trusts EC2 can be put on your own server.
- **Which statement decides?** Search the policy for the **action** name (the verb), then check that statement's
  Action → Resource → Condition. Don't start from the target (the noun).
- **Decode the long message:** `aws sts decode-authorization-message --encoded-message <text> --query DecodedMessage --output text`.
  Read `explicitDeny` (key **and** value) and `matchedStatements` (`[]` = nothing matched). `context.conditions`
  shows many keys AWS had, but **not all** (request tags didn't appear even when sent), so a missing key is a
  clue, not proof.
- **Compare the resource character by character** with the statement's pattern. `*` only covers the text
  where it sits: `keypair/*` never matches `key-pair/sre-lab`.
- **A failed apply doesn't roll back.** Fix the permission, rerun: Terraform adds only what's missing.
- **Silent failures:** a tool can get AccessDenied, ignore it, and still say "complete" (Terraform's
  termination-protection call). Only CloudTrail shows it: look for `errorCode` in the event.
- **Permission is checked before state:** `UnauthorizedOperation` = fenced; `IncorrectInstanceState` = permission passed.
- **Explicit deny → fix the request, not the Allow.** No Allow can beat it. First ask: can the request comply
  (add the tag, change the setting)? Only loosen the Deny if the rule itself is wrong.
- **`Null` condition:** `"aws:RequestTag/Owner": "true"` = true when the key is **missing**. The value is never checked.
- **The operator can't read IAM** (`list-policies` → implicit deny): read the policy as `gt`.
  `aws iam get-policy-version --policy-arn <arn> --version-id v1 --profile gt` (a new policy starts at `v1`;
  `DefaultVersionId` from `list-policies --scope Local` says which one is live).
- **Memory vs logs disagree? Trust the logs.** `lookup-events` by time window, sorted, shows the whole sequence.
- **Denied action you never wrote in code? It's a side effect.** One Terraform resource = several API calls.
  `aws_security_group` creates the group, then **revokes AWS's default allow-all egress rule**
  (`RevokeSecurityGroupEgress`), so only rules in code exist. The error's first words say which step
  ("revoking default IPv4 egress rule"). Look the resource up in the Terraform registry docs.
- **One call, two resources, both must pass:** `StartSession` = instance + session document; rule changes
  (`Authorize*`/`Revoke*`/`ModifySecurityGroupRules`) = group + rule. A tag condition in a statement that lists
  both fails for the untagged one → split into one statement per resource. Error moved from `security-group/` to
  `security-group-rule/`? The first check passed; fix the next one.
- **Before adding a permission: does it add power?** Compare with what's already allowed on the same resources
  (Modify = Revoke + Authorize in one step → no new power, fence still on the group).
- **Similar names are different resource types:** `security-group/*` ≠ `security-group-rule/*`. Match the
  error's resource to the statement whose pattern really covers it, then add the action **there**.

## ABAC: fencing by tag (operator policy, Nov 23)
- Existing things: `aws:ResourceTag/Project`. New things: `aws:RequestTag/Project`. Both must be fenced.
- Lock the tag too, or the fence is useless: `CreateTags` only with `ec2:CreateAction` (tagging while creating).
- Before removing a permission, ask CloudTrail who uses it:
  `aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=<Action>` → `userAgent`, `requestParameters`.
  CloudTrail shows **usage, not necessity**: only a test proves a call is needed. Event history lags 5-15 min.
- "resource" twice: ARNs in a policy statement ≠ Terraform `resource` blocks counted by `plan`.
- **Tag lock side effect:** a new tag in `default_tags` → existing resources need `CreateTags` → **denied** for the
  operator. Tags inside a create call are fine. So for the operator: **tag change = destroy + apply**.
  (Plan `~` on existing resources = CreateTags calls coming; `+` = tags go on at creation.)
- **Plan counts:** in state + code differs = change `~`; in code, not in state = add `+`; `data.` = lookup, never counted.
- **After a failed apply:** `terraform state list` = what Terraform recorded (ignore `data.` lines: lookups, not
  created). A resource whose create **failed partway** is in state but **tainted** → next plan `-/+` (destroy +
  create), counted as 1 add + 1 destroy, not a change. Apply interrupted (Ctrl+C, sleep)? Also check AWS for
  orphans Terraform never recorded.
- **Destroy needs `-var` too.** Nov 26: destroy ran as gt71 (tfvars). `-auto-approve` skips the `yes`, and the
  last look at the plan with it: disposable things only.

## Git on Windows + WSL
- WSL `git status` shows dozens of changed files = CRLF line endings (Windows `core.autocrlf=true`, WSL not).
  Run Git from **PowerShell** only. Staged by mistake? `git reset` (unstages, keeps files).
- `branch -d` refuses after a squash merge (or an unmerged PR!). Check `git diff main <branch> --stat`: empty → `-D`.
  Empty = same **files**, not same commits (squash makes a new commit ID).
- After merging a PR, delete the branch in **both** places: `git branch -D x` (laptop) + `git push origin --delete x` (GitHub).
- `git fetch --prune` only removes laptop copies of branches **already gone** on GitHub. Ask GitHub live: `git ls-remote --heads origin`.
- Old branch, `main` moved on (diff useless)? Proof it's merged: `gh pr list --state all --json headRefName,state,headRefOid`
  → `MERGED` and `headRefOid` = the `ls-remote` tip (nothing pushed after the merge).
- "Up to date with 'origin/main'" = with the copy from the last fetch, not with GitHub right now.

## "Nothing found" is proof only if you looked in the right place
- `describe-*` looks in **one region** (your profile's: `aws configure get region`), **one account** (`aws sts get-caller-identity`).
- Tag keys and values are **case-sensitive**: `SRE-lab` ≠ `sre-lab`, `project` ≠ `Project`. A typo returns empty, no error.

## CloudTrail: who did what
- `aws cloudtrail describe-trails`: is there a trail? (empty = only Event history, 90 days)
- `aws cloudtrail get-trail-status --name sre-lab-trail`: `IsLogging`, last delivery to S3
- `aws cloudtrail lookup-events --lookup-attributes AttributeKey=EventName,AttributeValue=StartSession`: last 90 days, quick
- Trail files: `s3://sre-lab-cloudtrail-<account>/AWSLogs/<account>/CloudTrail/<region>/<yyyy>/<mm>/<dd>/`, every ~5 min
- No file in a 5-minute window = no API calls then, not lost data
- `aws cloudtrail validate-logs`: proves no log file was edited or deleted (needs log file validation on)
- Records **AWS API calls only**. SSH logins are inside the OS (`/var/log/auth.log`, `journalctl`), invisible to AWS.
  SSM sessions **do** show (`StartSession` is an API call).
- In an outage it answers "did anyone change anything just before?" (SG, instance type, IAM). For hardware or OOM
  it usually shows nothing, so check it second, not first.

## EC2 "status check failed" (on-call, first 5 minutes)
1. Acknowledge the page (or it escalates). Open the client's runbook if there is one.
2. User impact? Hit the site yourself. Sets the urgency and what you tell the client.
3. **Which** check failed?
   - **System** check = AWS side (host, power, network). Fix: **stop + start** (moves to new hardware;
     a reboot stays on the same host). Check the AWS Health Dashboard.
   - **Instance** check = inside the OS (OOM, disk full, kernel panic, network config). No SSH/SSM? Console:
     **Get system log** / **Get instance screenshot**. Often fixed by a reboot.
4. CloudWatch by default has CPU, network, disk I/O. **No memory, no disk space %** (needs the CloudWatch agent).
5. Update the ticket within SLA; escalate to the senior if not fixed in the agreed window.

**Before stop + start, check what you'd lose** (reboot keeps all of this; stop/start doesn't):
- **Instance store** data is wiped. Only on types with local disks (`d` in the name: `m5d`, `c5d`, `i3`, `i4i`).
  `t2`/`t3` have **none**: their 8 GiB root is **EBS**, which survives. (`g4dn.xlarge`: 125 GB NVMe instance store.)
  Has it? EC2 → Instance Types → the type → "Instance storage". **Using it?** On the box: `lsblk` (model
  "Amazon EC2 NVMe Instance Storage") + `df -h` (is it mounted, anything on it?). Has ≠ uses.
- **Public IP** changes unless it's an **Elastic IP** → DNS pointing at the old IP breaks. Fastest: the instance's
  Details/Networking tab, "Elastic IP addresses" field (or the Elastic IPs page, "Associated instance").
  (Behind a load balancer the instance IP doesn't matter.)
- **Spot**: AWS may not have capacity to start it again.
- It's a client's server: you didn't design it, so check, don't assume best practice was followed.

## Ansible hangs at the first task (Gathering Facts)
Hang = timeout somewhere. Split the layers, from the laptop:
1. `(Invoke-RestMethod https://checkip.amazonaws.com).Trim()` = `my_ip` in tfvars? (no → SG drops you)
2. `Test-NetConnection <ip> -Port 22` → `TcpTestSucceeded : True` = network + SG fine
3. WSL: `ssh -i ~/.ssh/sre-lab ec2-user@<ip> uptime` works = server + SSH fine → the problem is Ansible on my side
4. WSL: `ps aux | grep -E "ansible|ssh" | grep -v grep` → `ssh: /root/.ansible/cp/<id> [mux]` left by an
   interrupted run (shared SSH connection that never went idle) → `kill <pid>`, re-run
- No `PLAY RECAP` = the run was cut off. Re-run: `changed=0` proves the earlier run had finished. (Nov 29)
## 6. Write it down
Copy `TEMPLATE.md`. Note the time of each thing you saw and did.
