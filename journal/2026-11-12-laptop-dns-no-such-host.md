# Incident: `terraform destroy` fails with "no such host" (laptop DNS glitch). 2026-11-12

**Not a chaos scenario.** A real problem on my laptop's network. Second time (also during a destroy on 2026-11-09).
**When:** between 14:56 and 15:30 IST (not timed exactly)  **Time lost:** a few minutes
**Impact:** none on AWS. Terraform couldn't reach AWS, so nothing was changed.

## Symptom
```
Error: Retrieving AWS account details: validating provider credentials: retrieving caller identity from STS:
... Post "https://sts.us-east-1.amazonaws.com/": dial tcp: lookup sts.us-east-1.amazonaws.com: no such host
```

## What I did
- Read the error from the **end**: `lookup ...: no such host` = the DNS lookup failed. Terraform never connected to AWS.
  "credentials" and "STS" appear only because checking identity is the first thing Terraform does.
- `Resolve-DnsName sts.us-east-1.amazonaws.com` → resolved to `13.217.78.225`. DNS worked again.
- Re-ran `terraform destroy` → worked (10 destroyed, `inventory.ini` deleted).

## Root cause
A one-off DNS failure somewhere in laptop → Wi-Fi router → ISP DNS server. DNS uses UDP, which doesn't retry by
itself, so one dropped or bad answer is enough to fail one lookup. Exact cause unknown.

## How to recognise DNS errors
- `no such host`, `could not resolve host`, `NXDOMAIN`, `Temporary failure in name resolution` → **DNS**
- `connection refused`, `timed out` → the name resolved; the problem is the connection

## If it happens a third time
1. `Get-DnsClientServerAddress` → which DNS server is the laptop using (router? ISP?)
2. Test it vs a public one: `Resolve-DnsName sts.us-east-1.amazonaws.com -Server 1.1.1.1`
3. If the router/ISP is the flaky one, set the Wi-Fi adapter's DNS to `1.1.1.1` and `8.8.8.8`.
