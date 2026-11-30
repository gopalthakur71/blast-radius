# PR #9, branch cleanup, "is it really gone?" Level 2, 2026-11-28

**Status: in progress, paused 12:19.** 11:18-11:28 + 11:40-12:19 (49 min so far). Branch `ssm-runas-gt71`, uncommitted.
**Logged in with:** laptop CLI, `gt` (read-only checks so far). No server up.

## 1. PR #9 (Nov 27 pm work)
- `git add -A --dry-run` → 7 files, none secret. `-A` = new + changed + deleted, whole repo (`-u` skips new files).
- Commit `6450fec`, push `-u`, `gh pr create` → #9, squash-merged → `main` = `6b98953` (new ID: squash).
- Before the pull, `git switch main` said "up to date with origin/main": that's the copy from the last fetch, not GitHub now.
- `git diff main ssm-session-scope --stat` empty → `branch -D` + `push origin --delete`.
  My reason "empty because I squashed" was half right: diff compares **files**; squash only explains the new ID.

## 2. Four old branches never deleted on GitHub
- Predicted `git fetch --prune` deletes 4. It printed **nothing**.
- `git ls-remote --heads origin` (asks GitHub live): `cloudtrail-trail`, `journal-nov-18`, `lab-access-hardening`,
  `retry-before-restart` all still there. In past sessions I only deleted them on the laptop.
- `main` has moved on, so `git diff main <branch>` can't prove they're merged. Used
  `gh pr list --state all --json headRefName,state,headRefOid`: all `MERGED`, and each `headRefOid` = the `ls-remote` tip
  (#7 `3f4682e`, #6 `b888063`, #5 `478a464`, #4 `d37f447`) → nothing pushed after the merge → deleted on GitHub.

## 3. Review quiz: OOM kill (Oct 30)
- Cold: nothing. After re-reading: symptom ✘ (gave the cause), `dmesg` ½, fix ✘.
- Wrong: "we ran the OOM killer" → the **kernel** sent SIGKILL; **systemd** `Restart=on-failure` restarted it.
- Wrong: "restart stops it happening again" → restart is **recovery**. Prevention = fix the leak; contain it with
  `MemoryMax=` in the unit (systemd kills only the app, before the kernel picks a victim). Bigger box only buys time.
- Detection question left open → hands-on refresher after today's planned work.

## 4. Was the Nov 27 destroy real?
- `describe-instances` (Project=sre-lab, not terminated) → empty, as predicted.
- But empty only proves something if you asked in the right place: one **region** (`aws configure get region` =
  `us-east-1` = level0 `default`), one **account/profile**, and an exact **case-sensitive** tag filter.
  I thought the tag filter covered all regions. It doesn't.

## 5. Next: prove the StartSession fence says no (done Nov 29: implicit deny, see 2026-11-29 entry)
- Prediction: operator `start-session` on an untagged instance is denied by `SsmStartSessionOnLabInstances`
  (condition `ssm:resourceTag/Project = sre-lab` false → no Allow). ✔ in principle; still to see the real error.
- Open: will it say "explicit deny" or "no identity-based policy allows"?

## Mistakes
- Skipped predictions three times; didn't paste the safety-check output (diff, PR comparison).
- `-u` question still unanswered.
- Thought filters search every region.

## What I'd say in an interview
- "How do you know that branch is safe to delete?" The PR is merged and its last commit equals the branch tip
  on the remote, so nothing was added after the merge.
- "Your script found no instances. Are you sure there are none?" Only in that account, that region, with that
  exact filter. I'd confirm the profile and region, and widen the filter, before calling it gone.
