# ECR: registry stack and a least-privilege push, found one AccessDenied at a time. Level 2, 2026-12-03

**Scenario:** put the lab image in a private ECR repo, created and pushed by `sre-lab-operator`, not the admin.
Operator started with **no** ECR rights; every permission was added only after AWS refused the call.
**Time:** 11:56-13:53, 15:40-16:47 (184 min). **Status:** image `webapp:90ff4f8` in ECR, PR #12 open.

## Git housekeeping (start of the day)
- PR #11 was already merged (squash, `73597ba`) and `docker-basics` deleted on GitHub.
- `git switch main` **refused**: my 3 uncommitted journal files differ on old local `main`, and switching would
  overwrite them. Fix: `git stash` → `git switch main` → `git pull` (fast-forward) → `git stash pop`.
- `git pull` on `docker-basics` failed: "no such ref was fetched" (its remote branch was gone).
- **Working directory ≠ branch.** One folder; a branch is a name for a commit. Uncommitted edits sit in the folder
  on top of the branch and follow me on a switch unless Git would have to overwrite them.
  `git switch -c ecr` worked because the new branch starts at the same commit, so nothing differs.
- `git branch -d docker-basics`: warning "merged to `origin/docker-basics` but not yet merged to HEAD". HEAD = where
  I am (`main`). Squash made a new commit, so `3488902` isn't in main's history; Git allowed `-d` only because the
  stale remote-tracking copy still had it. `git fetch --prune` removed that copy (predicted ✔).
- `ssm-runas-gt71` still exists on GitHub (never deleted after PR #10). Harmless.

## Design: where the repo lives
New stack `infra/registry`, applied by **operator**.
- Not `level0`: that stack is destroyed most sessions, and destroying a repo **deletes its images**
  (Terraform even refuses with `RepositoryNotEmptyException` unless `force_delete = true`).
- Not `access` / `budget`: different purpose (identity / cost). Separate state = a mistake in one stack can't
  wreck another (blast radius). "Operator uses it" was not the reason: who *creates* and who *pushes* are separate questions.
- Cost: repo free; storage about $0.10 per GB-month (~150 MB image ≈ 1.5 cents); same-region pulls to EC2 free.

`ecr.tf` (written by me): `name = "webapp"`, `image_tag_mutability = "IMMUTABLE"`, `scan_on_push = true`.
Bugs on the way: `name = blast-radius` without quotes (read as a **reference**: "must be followed by an attribute
access"); the `image_scanning_configuration` block outside the resource; `immutable` in lowercase.
Two names: the second label (`"webapp"` in `resource "aws_ecr_repository" "webapp"`) is Terraform's own; `name` is what AWS sees.

**IMMUTABLE + commit-ID tags:** a tag can't be moved to a different image. `v1..v7` doesn't say which code is inside
`v7`; tag `90ff4f8` *is* the pointer (`git show 90ff4f8`).

## The AccessDenied ladder (each fix only after the error)
| # | Command | Error | Added |
|---|---|---|---|
| 1 | `plan` | none (surprise) | – |
| 2 | `apply` | `ecr:CreateRepository` on `repository/webapp` | `EcrCreateOnlyIfTaggedLab` (with `aws:RequestTag/Project`) |
| 3 | `apply` | `ecr:TagResource` (tags at create = second check: drill 4 side effect) | same statement |
| 4 | `apply` | **reading** ECR Repository: `ecr:DescribeRepositories`. Repo **was created**, state `(tainted)` | `EcrReadWebappRepo`, no condition |
| 5 | `plan` | `ecr:ListTagsForResource` (refresh) | read statement |
| 6 | `docker login` | `ecr:GetAuthorizationToken` on `*` | `EcrLoginToken`, `*` |
| 7 | `docker push` | `403 Forbidden` on HEAD `/v2/webapp/blobs/...`, no action name | `EcrPushWebapp`: 5 upload actions from AWS docs |
| 8 | `docker push` | `403` on HEAD `/v2/webapp/manifests/...` (layers already `Pushed`) | `ecr:BatchGetImage` |

**Why plan passed at #1 but failed at #5:** `plan` reads only what is **in the state** (refresh). Empty state → no ECR
call → no permission checked. Once `webapp` was in state, plan had to read it. Permissions are checked per API call, when made.

**`creating` vs `reading` in the error** = whether the thing exists in AWS. At #4 it did.

**Tainted → untaint, not replace.** Replace needs `ecr:DeleteRepository`, which would let operator wipe the registry
any day. I checked `terraform show` against the code, then `terraform untaint aws_ecr_repository.webapp` → plan "No changes".
`untaint` edits only the local state file; no AWS call.

**Reads in their own statement:** a condition applies to every action in its statement. `aws:RequestTag` exists only
when a request sets tags; a read has none → condition false → silent implicit deny (drill 2). Request tags for things
being born, resource tags (`aws:ResourceTag`) for things that exist.

**No `ecr:*`:** it would include `PutImageTagMutability` (turn IMMUTABLE off), `BatchDeleteImage`/`DeleteRepository`,
`SetRepositoryPolicy` (share with other accounts): the pusher could undo the repo's own rules.

## Mistakes worth remembering
- Pasted the ECR statement **over** `Ec2LaunchOnlySmallLabInstances` instead of adding it: would have removed
  `ec2:RunInstances` and broken `level0`. Caught in `git diff` before apply; `git restore`. Always read the diff of a policy.
- Silent ones (`validate` passes): `ecr:DescribeRespoitories` typo (never matches), `ec2:InstanceType` condition on an ECR
  action (never true). AWS-only: `sid = "EcrPushWebapp "`, trailing space → `MalformedPolicyDocument`, error points at
  the policy resource (line 37), not the statement.
- Said "explicit deny" for "no identity-based policy allows" (it's implicit; slip, not a misunderstanding).
- Predicted "no error" four times; the ladder kept going.

## Docker side
- AWS CLI v2 installed **in WSL** (root, `./aws/install`); zip first landed in the repo folder, moved to `~`.
- No second copy of keys: `~/.bashrc` exports `AWS_CONFIG_FILE` / `AWS_SHARED_CREDENTIALS_FILE` → `/mnt/c/Users/gopal/.aws/`.
- Login: `aws ecr get-login-password --profile sre-lab-operator | docker login --username AWS --password-stdin <account>.dkr.ecr.us-east-1.amazonaws.com`
  (12 h token, stored in `/root/.docker/config.json`; real teams use the ECR credential helper).
- `docker tag webapp:latest <registry>/webapp:90ff4f8`: a tag is another name, same image ID.
- Push digest `sha256:aa559f624e7a...` = local image ID → ECR holds exactly what I built. Second push: `Layer already exists`
  (HEAD check skips uploads). Repo shows the tag plus 2 untagged entries from the same push (platform image + BuildKit build record).
- `HEAD` in the 403 = an HTTP method ("do you have this?"), not Git's HEAD. Docker speaks the registry protocol, not AWS,
  so its errors carry no IAM action: map them from AWS docs (blobs → layer actions, manifests → `BatchGetImage`).

## What I'd say in an interview
"I put the registry in its own Terraform stack because it outlives the servers: destroying a repo deletes the images.
The operator that pushes got four statements and nothing more: create and tag only `webapp`, and only if it's born with
the project tag; read only `webapp`, in a separate statement because reads carry no request tags; the login token on `*`
because it's registry-wide; and the push actions on `webapp` only, deliberately without delete, which is why I untainted
instead of letting Terraform replace the repo. I didn't guess the list: each AccessDenied, and one bare 403 from Docker,
told me the next permission. Tags are commit IDs on an IMMUTABLE repo, so a tag always means the same code."

## Next
Recap of today first thing Dec 4 (my request). Merge PR #12. Server pulls from ECR and runs the container
(instance role needs pull rights: who passes which role → PassRole hook). Optional: prove IMMUTABLE with a second push of `90ff4f8`.
