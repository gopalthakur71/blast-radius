# Review list (spaced recall)

So old lessons don't fade. Claude runs it and updates this file every session.

**The routine (from 2026-12-01): woven in, never a separate block**
Refreshers ride along with the new work. No "review session", no quiz block before the lab starts.
- **Hook questions:** when a Docker step touches an old lesson (see the Docker hook column), Claude asks the
  refresher right there, 1 question, answered from memory first, then checked in my own journal.
- **Peppered quiz questions:** any due item, asked at any natural pause in the session (waits for `apply`,
  `docker build` or Ansible, between steps), not only when a hook comes up.
- **Docker twin re-break, every 3rd session:** Claude quietly breaks the Docker version of an old lesson
  (e.g. OOM inside a container). Ticket only, no hints, timed. It counts as that day's Docker practice too.
- **Cap:** 2-3 refreshers per session, each about 2 min, at most 1 follow-up. Due items that don't fit roll over.
- **Explain-back, every session end (2 min):** today's lesson in 3-4 sentences.

Claude picks which due items to ask from "Next due" (most overdue first) and updates this file every session.

| Item | Journal | Docker hook | Last reviewed | Result | Gap | Next due |
|---|---|---|---|---|---|---|
| OOM kill (Level 0) | 2026-10-30-level0-oom-kill.md | Container memory limit, exit 137, `OOMKilled` in `docker inspect` | 2026-12-30 | right (container twin): 137 = 128 + 9, OOM killer, `dmesg` from memory; restart ≠ fix | 1 wk | 2027-01-06 |
| Chaos `bad_execstart` (203/EXEC) | 2026-11-09-level0-bad-execstart.md | Container `exec format error` / wrong `CMD` path | 2026-12-01 | meaning right ("systemd couldn't start the program"); mixed in strace from s8, cause (typo uvicron) not mentioned | 1 wk | 2026-12-14 (Dec 8-13 away) |
| Chaos `stop_service` | 2026-11-10-level0-stop-service.md | `--restart` policy vs systemd `Restart=` | 2027-01-02 | half: Docker default policy `no` right; forgot the word `unless-stopped` and the systemd side (`Restart=on-failure`) | 3 d | 2027-01-05 |
| Drift: SSH opened in console (`plan`) | 2026-11-10-level0-drift-ssh-open.md | Opening the container port in the SG: Terraform, not console | never | – | – | 2026-12-02 |
| Chaos `s8` (EACCES, chown) | 2026-11-12-level0-s8-permission-denied.md | Volume owned by root, container runs as non-root | 2026-12-01 | half (hook from pip Errno 13): knew EACCES came from strace, not the incident or fix | 3 d | 2026-12-04 |
| Chaos `s9` (no exec bit) | 2026-11-13-level0-s9-no-exec-bit.md | Entrypoint script without exec bit in the image | never | – | – | 2026-12-02 |
| Chaos `s10` (bad shebang) | 2026-11-16-level0-s10-bad-shebang.md | Entrypoint script with CRLF / bad shebang | never | – | – | 2026-12-04 |
| Hidden drift `--check --diff` | 2026-11-16-level1-hidden-drift-check-diff.md | Ansible Docker tasks in `--check --diff` | never | – | – | 2026-12-04 |
| Health check + timer, retries | 2026-11-17-level1.5-healthcheck-script-timer.md | Dockerfile `HEALTHCHECK`, health column in `docker ps` | never | – | – | 2026-12-14 (Dec 6-13 away) |
| 5xx-per-minute parser (dicts) | 2026-11-20-level1.5-5xx-log-parser.md | `docker logs webapp` piped into `parse5xx.py` | never | – | – | 2026-12-04 |
| PassRole escalation | 2026-11-21-level2-least-privilege-operator-run-as.md | Instance role pulling from ECR (who passes which role) | 2026-12-01 | half: said "every resource"; found 1 of 2 limits in operator.tf (service, missed the one-role resource) | 3 d | 2026-12-04 |
| ABAC tag fence + tag laundering | 2026-11-23-level2-abac-tag-scoping.md | Tagging the ECR repo at create | 2026-12-03 | half (hook from ECR statement): "the condition the operator works on"; missed born-tagged → later fences + budget | 3 d | 2026-12-14 (Dec 6-13 away) |
| Drill 1: resource pattern (`keypair`) | 2026-11-23-level2-abac-tag-scoping.md | ECR repo ARN pattern in the operator policy | never | – | – | 2026-12-04 |
| Drill 2: condition, silent failure | 2026-11-23-level2-abac-tag-scoping.md | Condition on ECR actions | 2026-12-03 | missed (hook: read action under `aws:RequestTag` condition): did not recall; also typo `DescribeRespoitories` = same silent class | 3 d | 2026-12-14 (Dec 6-13 away) |
| Drill 3: explicit deny (guardrail) | 2026-11-24-level2-accessdenied-drill3.md | Guardrail Deny hit while creating ECR | never | – | – | 2026-12-14 (Dec 6-13 away) |
| StartSession fence + ModifySecurityGroupRules incident | 2026-11-27-level2-ssm-startsession-modify-rules.md | Logging in to the Docker host as operator | 2026-11-29 | wording right, reason half | 3 d | 2026-12-02 |
| Stale Ansible `[mux]` (hang, plain SSH OK) | 2026-11-29-level2-startsession-deny-stale-ansible-mux.md | Ansible hang while Docker installs | never | – | – | 2026-12-02 |
| Drill 4: side effect, tainted | 2026-11-27-level2-accessdenied-drill4.md | `docker login` needs `ecr:GetAuthorizationToken` on `*` (side effect) | 2026-12-03 | right (hook: `ecr:TagResource` on create): named drill 4 + side effects; spotted `(tainted)`, predicted replace ✔; how to clear needed own journal | 1 wk | 2026-12-14 (Dec 6-13 away) |
| Terraform import + authoritative `tags` (gt71) | 2026-11-30-level2-gt71-import-run-as.md | Importing a hand-made ECR repo | never | explain-back: tags reason wrong (said "for the fence") | – | 2026-12-02 |
| Docker: build vs run (`CMD` at run, exit 2 vs 127) | 2026-12-01-level2-docker-first-image.md | – | 2027-01-02 | missed: said `docker build` fails without `COPY --from=build` (it is the run) | 3 d | 2027-01-05 |
| Docker: layer cache cascade, order by change rate | 2026-12-01-level2-docker-first-image.md | – | 2026-12-02 | partly (said "error"; cascade right on follow-up) | 3 d | 2026-12-05 |
| Terraform: `plan` reads only what is in state (refresh); permission checked per call; `untaint` vs replace | 2026-12-03-level2-ecr-push-least-privilege.md | – | 2027-01-02 | half: a hand-made SG would not show ✔; left out the refresh (asks AWS only about what is in state) | 3 d | 2027-01-05 |
| Docker: `0.0.0.0` vs `127.0.0.1` vs `-p` vs SG | 2026-12-01-level2-docker-first-image.md | – | 2027-01-02 | right: `8080:8000` explained from memory in the recap | 1 wk | 2027-01-09 |
| VPC: public subnet = route table `0.0.0.0/0 → igw` (IGW on the VPC) | 2026-12-01-level2-docker-first-image.md | ECR pull from a private subnet needs NAT or VPC endpoints | 2026-12-01 | missed (named SG + NACL only) | 3 d | 2026-12-04 |
| VPC: SG stateful vs NACL stateless (ephemeral 1024-65535, rule order) | 2026-12-01-level2-docker-first-image.md | Container port reachable on host but times out from outside | 2026-12-01 | missed (restated the question) | 3 d | 2026-12-04 |
| Container OOM + restart policy (cgroup vs server OOM, 52 vs 7, leak vs spike vs small limit) | 2026-12-30-level2-container-oom-restart-policy.md | – | 2027-01-02 | half: port clash, 128 MB limit, exit 52 right; exit 7, 137 / `OOMKilled` / `dmesg` and the restart part missing | 3 d | 2027-01-05 |
| SG vs its rules as separate resources (why a `my_ip` change doesn't touch the SG) | 2026-12-30-level2-container-oom-restart-policy.md | – | 2027-01-02 | missed: named both rules, but said the group stays because of port 22; predicted 2 to add | 3 d | 2027-01-05 |
| Multi-stage build (what it is, what stays in stage 1, when it saves a lot) | 2027-01-02-level2-ansible-docker-multi-stage.md | – | 2027-01-02 | half (explain-back): main idea right; mixed in the cache, said it always saves a lot; model answer given | 3 d | 2027-01-05 |
| Ansible: which module for which job; `ok` vs `changed`; why a handler makes 25 vs 24 | 2027-01-02-level2-ansible-docker-multi-stage.md | – | 2027-01-02 | learned today; second run `changed=0` predicted ✔ | 3 d | 2027-01-05 |

Away Dec 6-13: nothing is due then; anything that falls due moves to Dec 14.

## Log
One line per review: date, item, quiz or re-break, result, minutes.

- 2026-11-27: list created. OOM kill: couldn't recall the fix → homework.
- 2026-11-27: drill 4 explain-back: why-revoke right, resource-type matching missing.
- 2026-11-28: OOM quiz, cold: nothing. After re-reading: thought "we ran the OOM killer" (kernel did, systemd restarted) and that `Restart=on-failure` prevents it (recovery, not prevention: fix leak, `MemoryMax=`). Detection question left open. Refresher planned after today's work.
- 2026-11-29: StartSession on untagged instance: predicted implicit deny ✔, reason half (thought explicit needs "this kind of instance"; it needs a matching Deny). Tag laundering refresher: said "no tag write" (it's `CreateTags` with `ec2:CreateAction`); proved it from `operator.tf` + whole-folder `DeleteTags` search. ~15 min (user: too long; keep refreshers shorter). No explain-back (left in a hurry).
- 2026-11-30: 203/EXEC quiz wrong ("daemon-reload"). Import explain-back: plan proof right, why-copy-tags wrong → added to list.
- 2026-12-01: routine changed to woven-in refreshers (Docker hooks, peppered quiz). s8 skipped. PassRole half (checked operator.tf, 1 of 2 limits). 203/EXEC meaning right (hook from `Exited (0)`), strace mixed in from s8.
- 2026-12-01: OOM hook (exit 137 after `docker stop`): remembered SIGKILL; `dmesg` line not recalled. Taught SIGTERM vs SIGKILL.
- 2026-12-01 pm: stop_service quiz skipped. Dockerfile: "CMD runs at docker run" answered right twice.
- 2026-12-01 pm: s8 hook (pip `Errno 13` in Docker build): remembered EACCES + strace, not the incident.
- 2026-12-01: day recall (explain-back) moved to the start of the next session at my request.
- 2026-12-01 eve: VPC check (Q1 route table missed, IGW placed on the subnet; Q2 NACL stateless missed). Both added to the list. Away now Dec 6-13 (was 8-13).
- 2026-12-02 pm: layer cache quiz (why `COPY main.py` below pip): said moving it up would error (build vs run mixed in); follow-up "everything rebuilds" right. ~3 min.
- 2026-12-02 pm: explain-back: BuildKit "faster" (was the cache), "image smaller" (was the build context), "pushed to main" (branch + open PR). Why `/opt/webapp` root-owned: half (missed "build runs as root until `USER`").
- 2026-12-03: drill 4 hook (`ecr:TagResource` on create) ✔ + tainted ✔; drill 2 hook (read under `aws:RequestTag`) missed; ABAC "why born tagged" half; plan-vs-refresh learned. No explain-back yet (paused 13:53).
- 2026-12-03 pm: least privilege "why not `ecr:*`": principle right, concrete harm missing (given). Explain-back: stack reasons right (cost emphasis backwards), statements named without whys, how-found missing. Full recap moved to start of Dec 4 at my request.
- 2026-12-04 am: Dec 3 recap (plan vs refresh): first half ✔, second half mixed "mismatch" + taint into the failure; retry still merged A (read AccessDenied) and B (taint → replace); model answer given. Drift follow-up ✔. PassRole hook: said "AWS checks the roles / PassRole" for pull time; launch (operator, PassRole) vs pull (role `web`) given. Operator keys on server: least privilege ✔, expiring creds missing. `-var aws_profile` hook: identity ✔, command forgotten. ~15 min.
- 2026-12-22: live server prune check (~80 min, mine): reasoned well from evidence (asked to check earlier runs before concluding, guessed "parent" chain). "Why not `prune -af` every night?": answered same session, said `-a` = all unused (it adds internal/frontend types) and that chains block it (they don't without `until`); missed the trade-off (cache = deploy speed + no PyPI/npm dependency), which was in my own Dec 16 journal. Model answer given. Re-ask later.
- 2026-12-22: Dec 4 explain-back (asked for a "what" recap first, 18-day gap). Operator keys on server: "worst thing, docs say no", no concrete harm, word "instance profile" missing; 3 reasons given (blast radius, never-expiring keys, CloudTrail attribution). Why role `web`: users vs resources roughly ✔; missed "AWS checks the caller's credentials = assumed-role web, even with gt71 logged in"; role = identity without permanent keys + trust policy. Re-ask both.
- 2026-12-30: server credentials hook (`docker login`): "the server's role" ✔. OOM twin ✔ (137, OOM killer, `dmesg`). Why no restart: systemd vs Docker ✔, missed that `dockerd` runs with policy `no`. "`restarts=1`, so it's fixed?" ✔ (missed twice in Nov). Refresh half. SG vs rules skipped. Explain-back: full and in order; missing destroy cut short, Ansible vs Docker, daemon not started.
- 2027-01-02: recap of Dec 30 in the right order (thought the IP caused 5 instead of 7; it was the unfinished destroy). stop_service half, plan vs state half, `-p` ✔, SG vs rules missed, build vs run missed. Explain-back on multi-stage: main idea right, generic.
