# Incident: SSH opened to the internet by hand (drift). Level 0, 2026-11-10

**Scenario (fill in after solving):** console change to the security group: the SSH rule (port 22) source changed from my IP to `0.0.0.0/0`.
**Time to diagnose:** one `terraform plan` (under a minute)  **Time to fix:** one `terraform apply` (under a minute)

This was a planned drill: I made the change myself to learn drift detection. The story behind it: someone
"temporarily" opens SSH to the world while debugging at night and forgets to undo it.

## Symptom (what a user saw)
Nothing. The app kept working and SSH kept working. Drift like this is invisible to users,
which is what makes it dangerous: only a check against the code finds it.

## Timeline
Times are approximate (session 12:18 to about 13:00).
- 12:18  rebuilt the lab: `terraform apply` (9 added), updated the Ansible inventory IP, ran the playbook (ok=13 changed=10), `curl` returned version 0.1.0
- ~12:40  baseline `terraform plan` → `No changes`
- ~12:45  console: EC2 → Security Groups → `sg-0ba962bc57a9d25d9` → SSH rule source → `0.0.0.0/0`
- ~12:50  `terraform plan` → `~ aws_vpc_security_group_ingress_rule.ssh` will be updated in-place,
          `cidr_ipv4 = "0.0.0.0/0" -> "223.190.81.101/32"`, `Plan: 0 to add, 1 to change, 0 to destroy`
- ~12:53  `terraform apply` → `1 changed`; same instance ID and public IP (in-place update, server untouched)
- ~12:55  `terraform plan` → `No changes`

## Root cause
A manual change in the AWS console that was never put into the Terraform code.

## What gave it away
`terraform plan`. The arrow line shows live value (left) → value in code (right).
`~` means update in place; `-/+` would mean destroy and recreate (new instance, new IP).

## Dead ends
None. But I learned what to think through before choosing a fix:
- **Two ways to fix drift:** revert it (`terraform apply`, the code wins) or keep it (change the code so it matches).
  Ignoring it is never an option: the next unrelated `apply` would silently undo it.
- **Keeping it would have had a trap:** both the SSH and app rules use the same variable `my_ip`.
  Changing it in `terraform.tfvars` would also have opened port 8000 to the world. Keeping only the SSH change
  needs a new variable (`ssh_cidr`): declare it in `variables.tf`, use it in `main.tf`, set it in `terraform.tfvars`,
  add it to `terraform.tfvars.example`, and update the description and the README. Lesson: search where a value is used before changing it.
- **Variables vs. modules:** variables give "change once, applies everywhere". Modules are for reusing a whole setup
  (dev / staging / prod), which isn't needed yet.
- **Reviewing changes when working solo:** git history, read the plan as the review (`plan -out`), scanners
  (Checkov / tfsec would flag SSH open to 0.0.0.0/0), pull requests to myself, CI later.

## How I'd detect it automatically next time
- Run `terraform plan -detailed-exitcode` on a schedule (exit code 2 = drift) and alert on it.
- AWS Config rule `restricted-ssh` flags any security group with port 22 open to 0.0.0.0/0.
- Checkov / tfsec in CI stop the same mistake from getting into the code.
