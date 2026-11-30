# Review list (spaced recall)

So old lessons don't fade. Claude runs it and updates this file every session.

**The routine**
- **Quiz, every session start (3-5 min, no server):** Claude asks 3 short questions from items that are due.
  Answer from memory **first**, even a guess. Then check my own journal entry, not Google.
- **Re-break, every 3rd session start (10-15 min, server up):** Claude quietly breaks a due item as a **new
  variant** (not the same break). I get only the ticket, no hints, timed.
- **Explain-back, every session end (2 min):** today's lesson in 3-4 sentences.

**Spacing:** right and quick → next gap is longer (3 days → 1 week → 3 weeks → 6 weeks).
Wrong, slow or "I forgot" → back to 3 days. Dates count calendar days.

**Homework:** re-read the OOM incident ([2026-10-30-level0-oom-kill.md](2026-10-30-level0-oom-kill.md)), then
close it and write 3 lines from memory: symptom, what `dmesg` showed, the fix. It's first in the next quiz.

| Item | Journal | Last reviewed | Result | Gap | Next due |
|---|---|---|---|---|---|
| OOM kill (Level 0) | 2026-10-30-level0-oom-kill.md | 2026-11-28 | forgot (cold); re-read: symptom ✘, dmesg ½, fix ✘ | 3 d | 2026-12-01 |
| Chaos `bad_execstart` (203/EXEC) | 2026-11-09-level0-bad-execstart.md | 2026-11-30 | wrong: said "daemon-reload" (that is part of the fix, not the meaning) | 3 d | 2026-12-03 |
| Chaos `stop_service` | 2026-11-10-level0-stop-service.md | never | – | – | 2026-12-02 |
| Drift: SSH opened in console (`plan`) | 2026-11-10-level0-drift-ssh-open.md | never | – | – | 2026-12-02 |
| Chaos `s8` (EACCES, chown) | 2026-11-12-level0-s8-permission-denied.md | never | – | – | 2026-11-30 |
| Chaos `s9` (no exec bit) | 2026-11-13-level0-s9-no-exec-bit.md | never | – | – | 2026-12-02 |
| Chaos `s10` (bad shebang) | 2026-11-16-level0-s10-bad-shebang.md | never | – | – | 2026-12-04 |
| Hidden drift `--check --diff` | 2026-11-16-level1-hidden-drift-check-diff.md | never | – | – | 2026-12-04 |
| Health check + timer, retries | 2026-11-17-level1.5-healthcheck-script-timer.md | never | – | – | 2026-12-07 |
| 5xx-per-minute parser (dicts) | 2026-11-20-level1.5-5xx-log-parser.md | never | – | – | 2026-12-04 |
| PassRole escalation | 2026-11-21-level2-least-privilege-operator-run-as.md | 2026-11-22 | partly | 3 d | 2026-11-30 |
| ABAC tag fence + tag laundering | 2026-11-23-level2-abac-tag-scoping.md | 2026-11-29 | partly ("no tag write at all"; proved it in the file) | 3 d | 2026-12-02 |
| Drill 1: resource pattern (`keypair`) | 2026-11-23-level2-abac-tag-scoping.md | never | – | – | 2026-12-04 |
| Drill 2: condition, silent failure | 2026-11-23-level2-abac-tag-scoping.md | never | – | – | 2026-12-04 |
| Drill 3: explicit deny (guardrail) | 2026-11-24-level2-accessdenied-drill3.md | never | – | – | 2026-12-07 |
| StartSession fence + ModifySecurityGroupRules incident | 2026-11-27-level2-ssm-startsession-modify-rules.md | 2026-11-29 | wording right, reason half | 3 d | 2026-12-02 |
| Stale Ansible `[mux]` (hang, plain SSH OK) | 2026-11-29-level2-startsession-deny-stale-ansible-mux.md | never | – | – | 2026-12-02 |
| Drill 4: side effect, tainted | 2026-11-27-level2-accessdenied-drill4.md | 2026-11-27 | guided (needed hints) | 3 d | 2026-11-30 |
| Terraform import + authoritative `tags` (gt71) | 2026-11-30-level2-gt71-import-run-as.md | never | explain-back: tags reason wrong (said "for the fence") | – | 2026-12-02 |

Away Dec 8-13: nothing is due then; anything that falls due moves to Dec 14.

## Log
One line per review: date, item, quiz or re-break, result, minutes.

- 2026-11-27: list created. OOM kill: couldn't recall the fix → homework.
- 2026-11-27: drill 4 explain-back: why-revoke right, resource-type matching missing.
- 2026-11-28: OOM quiz, cold: nothing. After re-reading: thought "we ran the OOM killer" (kernel did, systemd restarted) and that `Restart=on-failure` prevents it (recovery, not prevention: fix leak, `MemoryMax=`). Detection question left open. Refresher planned after today's work.
- 2026-11-29: StartSession on untagged instance: predicted implicit deny ✔, reason half (thought explicit needs "this kind of instance"; it needs a matching Deny). Tag laundering refresher: said "no tag write" (it's `CreateTags` with `ec2:CreateAction`); proved it from `operator.tf` + whole-folder `DeleteTags` search. ~15 min (user: too long; keep refreshers shorter). No explain-back (left in a hurry).
- 2026-11-30: 203/EXEC quiz wrong ("daemon-reload"). Import explain-back: plan proof right, why-copy-tags wrong → added to list.
