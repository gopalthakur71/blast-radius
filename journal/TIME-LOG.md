# Practice time log

Add one row per session. Count practical work only, not planning chats.
Weekly target: 450 minutes (7.5 hours). Schedule is in `README.md`.

| Date | Start | End | Minutes | Level | What I did | Lost time on |
|---|---|---|---|---|---|---|
| 2026-11-09 | 16:28 | 17:38 | 70 | 0 | Rebuilt lab, deployed with Ansible, set up SSM login, solved chaos scenario `bad_execstart` | Home IP changed (firewall blocked SSH), Session Manager plugin install, DNS error during destroy |
| 2026-11-10 | 12:18 | 14:18 | 114 | 0 | Rebuilt lab; drift check (SSH opened to 0.0.0.0/0 in console, caught by plan, reverted by apply); chaos `stop_service` solved; learned strace on a healthy app; chaos `s8` diagnosed with strace (EACCES), fix not done yet. 6-min break 13:18–13:24 not counted | AWS CLI picked the wrong profile (meta-ad-banner); ran chaos.sh as ssm-user from the wrong folder |
| 2026-11-12 | 13:02 | 15:47 | 165 | 0, 1, 1.5 | Permanent `gt` profile; rebuilt lab; chaos `s8` re-broken and solved via SSM (strace refresher, chown fix); explained refused vs timeout, free vs available, 203/EXEC (Level 0 done); notify/handler proof with a code change; Terraform-generated inventory proved with destroy + apply (Level 1 done); git init, first commit, private GitHub repo `blast-radius` | Ran curl in WSL instead of on the server; DNS glitch during destroy (second time) |
| 2026-11-13 | 13:15 | 13:39 | 24 | 1.5 | First PR end to end: branch `journal-nov-12`, stage, commit, push with `-u`, `gh pr create`, review on GitHub, squash and merge, `git pull` (fast-forward). Learned merge vs squash and merge, why the squash commit gets a new ID, `-d` vs `-D`. Local branch not deleted yet | – |
| 2026-11-13 | 14:52 |  |  |  |  |  |
