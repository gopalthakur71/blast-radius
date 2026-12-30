# Disk at 81% on iconaeo: Docker build cache. Level 3 (early look), 2026-12-16

**Scenario:** first look at my own production Grafana (interview prep). Real server, so measure only, nothing broken on purpose.
**Time:** 12:54-13:55 (61 min), 14:28-15:04 (36 min); check on 2026-12-22 from 11:16. **Status:** fix **proven** (Dec 17 deploy freed 11.33 GB); no change needed to `deploy.sh`.

## Symptom
No user impact. The Linux node dashboard showed `/` at 81.2% used (30.2 of 37.2 GiB, 7.02 GiB available).

## What the dashboards said (last 7 days)
| Resource | Reading |
|---|---|
| CPU | ~98% idle, peak 12.5% on one core (Dec 11), load peak 0.75 on 2 cores |
| Memory | 39.6% of 4 GB, no OOM kills, no steady climb |
| Disk | 81.2% used → **closest to its limit** (my own conclusion, right) |

## Timeline
- My theory: nightly deploys leave old Docker images, and logs are never rotated.
- Free-space graph: ~5.9 GiB → jumped to ~7 GiB on Dec 11 about 15:15 IST, flat since. **Not falling**, so no "days left" to work out.
- Deploy logs: the Dec 11 run (15:06-15:11 IST) rebuilt the frontend (~4.5 min). Dec 12 was all `CACHED` (~40 s).
- `deploy.sh` already runs `docker image prune -f`, so old untagged images are cleaned up.
- `docker system df`: **build cache 23.91 GB (154 entries, 8 active, 22.46 GB reclaimable)**; images 3.02 GB; containers < 1 MB; one unused volume, 44 MB (leave it alone).

## Root cause
Docker build cache. `docker image prune` does not touch it; `docker builder prune` does.
Not confirmed: whether Docker trims this cache by itself when the disk is tight (would explain the plateau), and what exactly was freed on Dec 11.

## What gave it away
`docker system df`. One command splits Docker's disk use into images, containers, volumes and build cache.

## Dead ends
- "Old images fill the disk": close, but the script already handles them.
- "Logs": only ~5 GB is left for Linux, logs and everything else. Compose sets no log limit, so still worth checking.

## Fix (merged, waiting for a deploy)
Worktree `E:\iconaeo-cache-fix`, branch `fix/build-cache-cleanup`, from `origin/main`. Add to the end of `scripts/deploy.sh`,
below `docker image prune`:
```
echo "[deploy] pruning build cache unused for 7 days..."
docker builder prune -f --filter until=168h | tail -1 || true
```
Commit `66fb150`, PR #30, merged 14:52 IST, tests on `main` green. The server syncs to `main` before running `deploy.sh`,
so the next deploy is the first to use it. Today's scheduled deploy (14:25-14:30 IST) ran before the merge, with the old script.

**"Before" numbers (15:03 IST, after today's old-script deploy):**
| | 13:xx (first look) | 15:03 |
|---|---|---|
| Build cache | 23.91 GB, 154 entries | **20.92 GB, 150 entries** (19.47 GB reclaimable) |
| Disk `/` | 81.2% (Grafana) | **73%, 9.8 GB free** (`df -h`) |
| Images | 3.024 GB | 3.024 GB |

**The cache shrank by ~3 GB without my fix.** It happened between the two readings, and the old-script deploy ran in that time.
Likely Docker trimming its own cache during a build (same pattern as Dec 11). Not confirmed.

## Learned
- A table or single number shows *now*; only a line graph shows growth.
- Dashboard times are IST (the browser's time), not UTC.
- OOM kill: the kernel does it. Work in progress is lost; the site comes back only with a restart policy (iconaeo: `unless-stopped`).
- Why cleanup goes last: with `set -e`, a failed step stops the script before the cleanup, so the cache is kept for a quick retry.
  Tests failing on GitHub is different: the script never starts (happened Dec 10).
- The fix lines are Bash **inside the file**, not commands for PowerShell (`||` is a parser error in PowerShell 5.1).
- Build cache = saved results of Dockerfile steps, not error logs. Deleting it loses time, not data; a full rebuild also needs npm/PyPI to be up. Volumes are different: they can hold real data.
- Lint = style and likely mistakes; type check = wrong kind of data; tests = does it do the right thing. Jenkins and GitHub Actions are both runners; one is enough.
- `!412` runs history entry 412 at once; `!412:p` only prints it.

## How I'd detect it automatically next time
Alert on disk above 85%, and keep the cleanup in the deploy script instead of a manual runbook step (runbook 4.1 already had it).

## Check on 2026-12-22: did the fix work?
**My prediction:** build cache ~22 GB → 2-5 GB, because cache older than 7 days is removed. **Wrong:** 9.09 GB left (65 entries, 8 active, 7.64 GB reclaimable).

Rule for this check: **don't prune by hand before measuring**, or you can't tell whether the script did it.

**Deploy logs** (GitHub → Actions → CI / CD → *Deploy to Hetzner* → *Deploy over SSH*, search `pruning build cache`):
| Deploy | `Total:` |
|---|---|
| Dec 17 | **11.33 GB** (first run with the fix) |
| Dec 18 - Dec 22 | 0B |
20.92 GB − 11.33 GB ≈ 9.6 GB, close to the 9.09 GB now. So the drop was my fix, and later runs freed 0B because nothing had aged past 7 days.

**Why unused entries from 3 weeks ago survived** (I first thought they broke my rule):
- `docker system df -v`: `*` after the ID = **in use**, never pruned. SHARED true = also kept without `-a`.
- `docker builder prune --help`: here it is `docker buildx prune`; `-a` only adds internal/frontend **types**. My leftovers were all `regular`, so `-a` was not the answer (didn't add it to production on a hunch).
- `docker buildx du --verbose | grep -A 12 a3k18qejgzt6`: the 1.5 GB Playwright entry, created Nov 25, reclaimable, not shared. Every field said "delete me". New field: **Parents**.
- `docker buildx du --verbose | awk 'BEGIN{RS=""} /2026-11-25/' | grep -E "^ID|^ - |Description|Reclaimable|Last used"`: the whole Nov 25 build is **one chain** of 15 entries (base image → pip → playwright → COPY steps → `useradd + chown`). Every link was last used 3 weeks ago **except the last one** (`pa8il2ndv0ku`, 4 MB, used 4 days ago, usage count 19).
- **Cause:** each cache entry holds only its step's change, stacked on its parent, so BuildKit can only delete a chain from the end back. The recent last link keeps all 14 ancestors (2.1 GB). Likely (not proven): a fully cached build marks only the final link as used.

**Method:** expected = my rule (`until=168h`) minus the tool's documented exceptions (in use, shared/internal/frontend without `-a`). Then look for what doesn't fit, biggest first.

**Prediction for the Dec 25 deploy (Dec 26 at the latest):** `Total:` ≥ ~2.1 GB, as the Nov 25 chain ages out (last link used ~Dec 18 + 7 days). Could be more if other chains age out the same night.

## Next
1. Read the `Total:` of the Dec 25 and Dec 26 deploys and check the prediction above.
2. Login banner said **"System restart required"** (Dec 22): pending kernel update. Plan a reboot in a quiet window; don't do it during a measuring session.
3. Does Docker trim the cache by itself? Check its build cache limits on the server.
4. Disk alert; check the log size limit; is swap 0?
5. Deploys set for 00:30 IST really start between ~09:30 and 20:00 IST.
6. Remove the worktree `E:\iconaeo-cache-fix` and the merged branch once the fix is proven.
