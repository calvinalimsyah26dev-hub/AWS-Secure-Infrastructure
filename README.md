![Terraform Security Scan](https://github.com/YOUR-GITHUB-USERNAME/AWS-Secure-Infrastructure/actions/workflows/security-scan.yml/badge.svg)

# Secure AWS Cloud Infrastructure

**A secure AWS environment built from scratch, then rebuilt as code: least-privilege IAM, custom threat detections, a segmented private network, a hardened server with no SSH, and an automated security pipeline that blocks insecure changes before they reach AWS.**

> **Region:** Asia Pacific (Sydney) `ap-southeast-2` (plus `us-east-1` for global-event detections)
> **Account:** single standalone AWS account on the AWS Free plan
> **Built with:** AWS Console → Terraform · GitHub Actions · Checkov
> **Status:** Phases 0–5 complete ✅ · Phase 6 (attack simulation & incident response) in progress 🔄: 1 of 3 incidents done

---

## Contents

1. [Why this project exists](#1-why-this-project-exists)
2. [What I built (architecture)](#2-what-i-built)
3. [Skills demonstrated](#3-skills-demonstrated)
4. [Phase-by-phase summary](#4-phase-by-phase-summary)
5. [Critical mistakes I made and how I fixed them](#5-critical-mistakes-i-made-and-how-i-fixed-them)
6. [Design decisions & trade-offs](#6-design-decisions--trade-offs)
7. [Security frameworks mapping](#7-security-frameworks-mapping)
8. [Repository structure](#8-repository-structure)
9. [How to deploy it yourself](#9-how-to-deploy-it-yourself)
10. [Cost](#10-cost)
11. [What I'd do next / in production](#11-what-id-do-next--in-production)
12. [References](#12-references)

---

## 1. Why this project exists

### The problem
Most cloud security incidents don't come from exotic zero-day exploits. They come from **ordinary mistakes**: an over-privileged account, a long-lived access key that leaks, a server left open to the internet, an unencrypted bucket, or logging that was never switched on, so nobody notices the attack.

### What this project solves
It shows, end to end, how to build an AWS environment where those mistakes are **prevented, detected, or caught before deployment**:

| Common cloud failure | How this project addresses it |
|---|---|
| Over-privileged users, shared admin accounts | No standing admin rights: work happens through MFA-protected, time-limited roles |
| Leaked long-lived access keys | No access keys anywhere: humans use roles, the server uses an instance role, Terraform uses short-lived `aws login` credentials |
| Servers exposed to the internet | Private subnets with **no internet route**, no public IPs, no SSH (port 22 never open), access through AWS Systems Manager |
| Unencrypted or public data | KMS encryption with automatic key rotation, HTTPS-only bucket policies, public access blocked everywhere |
| Attacks going unnoticed | CloudTrail in all Regions, VPC Flow Logs, and **6 custom detection rules** that email alerts within minutes |
| Insecure changes slipping into production | Everything is Terraform, scanned by Checkov on every push. An insecure pull request is **automatically rejected** |

### The main point
Security isn't one tool. It's **layers that back each other up**:
**prevent** (least privilege, private network, encryption) → **detect** (logs and alerts) → **respond** (investigate and fix) → **automate** (infrastructure as code and CI checks so it stays secure).

I built each layer by hand first to understand it, then **rebuilt the whole thing as code** so it can be recreated, reviewed and scanned automatically.

---

## 2. What I built

```mermaid
flowchart TB
    subgraph People["Access (no access keys anywhere)"]
        U["IAM user<br/>MFA, no permissions of its own"] -->|switch role + MFA| RO["ReadOnlyRole"]
        U -->|switch role + MFA| AD["AdminRole"]
        U -->|switch role + MFA| AU["AuditRole"]
        AD -->|aws login<br/>short-lived creds| TF["Terraform"]
    end

    subgraph CI["GitHub"]
        GH["Push / Pull request"] --> GA["GitHub Actions<br/>fmt · validate · Checkov"]
    end

    subgraph Sydney["ap-southeast-2 (Sydney)"]
        subgraph VPC["tf-secure-vpc 10.1.0.0/16"]
            PUB["Public subnets ×2<br/>no auto public IPs"]
            subgraph PRIV["Private subnets ×2 (NO internet route)"]
                EC2["App server<br/>no public IP · no SSH key<br/>IMDSv2 · encrypted disk"]
            end
            EP["SSM interface endpoints<br/>(switchable)"]
            S3GW["S3 gateway endpoint"]
            NACL["NACL: deny SSH/RDP"]
        end
        S3["S3 app data<br/>SSE-KMS · versioned · HTTPS-only"]
        KMS["KMS key<br/>auto-rotation"]
        FL["VPC Flow Logs → S3"]
        CT["CloudTrail (all Regions)<br/>KMS-encrypted · log validation"]
        EBS["EventBridge rules ×3"] --> SNS1["SNS alerts"]
    end

    subgraph Virginia["us-east-1 (global events)"]
        EBV["EventBridge rules ×3<br/>root · IAM · sign-in"] --> SNS2["SNS alerts"]
    end

    TF --> VPC
    EC2 -->|443| EP
    EC2 --> S3GW --> S3
    S3 --- KMS
    CT --> EBS
    CT --> EBV
    SNS1 --> MAIL["📧 Email"]
    SNS2 --> MAIL
```

---

## 3. Skills demonstrated

| Area | What I can now do |
|---|---|
| **Identity & access management** | Design least-privilege access with roles, trust policies, MFA conditions and group-based permissions; remove standing admin rights |
| **Logging & monitoring** | Configure CloudTrail (multi-Region, KMS-encrypted, log validation) and VPC Flow Logs; investigate events in CloudTrail |
| **Detection engineering** | Write EventBridge detection rules mapped to **MITRE ATT&CK**, route alerts through SNS, and test every rule |
| **Network security** | Build a segmented VPC (public/private subnets), stateful security groups + stateless NACLs, private VPC endpoints |
| **Workload hardening** | Run a server with no public IP, no SSH, IMDSv2 enforced, encrypted disk, and an instance role scoped to one bucket |
| **Data protection** | Customer managed KMS keys with rotation, SSE-KMS, bucket policies enforcing HTTPS, versioning, lifecycle rules |
| **Infrastructure as Code** | Terraform with remote encrypted state, native state locking, `for_each`, multi-Region resources (AWS provider v6), variables and outputs |
| **DevSecOps / CI** | GitHub Actions pipeline running `fmt`, `validate` and Checkov on every push; proved it blocks insecure pull requests |
| **Security triage** | Decide which scanner findings to fix and which to accept with a written reason (including spotting false positives) |
| **Incident response** | Run a simulated incident end to end (detect, investigate, contain, eradicate, recover) and write a NIST-style incident report with a timeline, IOCs and MITRE mapping |
| **Troubleshooting & recovery** | Recover Terraform state after a failed apply, diagnose IAM and networking issues, and document root causes |
| **Cost awareness** | Design around Free plan limits; put paid resources (endpoints) behind an on/off switch |

---

## 4. Phase-by-phase summary

| Phase | Focus | Status |
|---|---|---|
| 0 | Secure account foundation | ✅ |
| 1 | Identity & access management (least privilege) | ✅ |
| 2 | Logging & custom detections | ✅ |
| 3 | Secure network (VPC) | ✅ |
| 4 | Secure workload (private EC2, KMS, S3) | ✅ |
| 5 | Everything as Terraform + CI security scanning | ✅ |
| 6 | Attack simulation & incident response | 🔄 In progress (IR-001 ✅) |

<details>
<summary><b>Phase 0: Secure account foundation</b></summary>

**Goal:** lock the account down before building anything in it.

| Control | What I did | Why |
|---|---|---|
| Sign-up type | **Sign up for AWS (advanced)**, Free plan | Full control over IAM and access to security services |
| Root MFA | Enabled MFA on the root user | Root has unrestricted access and can't be limited by policy |
| Root access keys | Confirmed none exist (CIS 1.4) | Root keys are among the highest-risk credentials in AWS |
| Cost guardrail | **Zero-spend budget** with email alerts | Catches unexpected charges, which can also signal a compromise |
| Region | Standardised on `ap-southeast-2` | Easier to audit and clean up |
| Admin identity | IAM user for daily work; root kept for billing and emergencies only | Never use the most powerful credential for routine work |

</details>

<details>
<summary><b>Phase 1: Identity & access management</b></summary>

**Goal:** my IAM user has **no permissions of its own**. All work happens by switching into a scoped role, with MFA, using temporary credentials.

```mermaid
flowchart TD
    U["IAM user<br/>(console password + MFA, no access keys)"] --> G["Group: CloudEngineers"]
    G --> P1["ForceMFA (customer managed)"]
    G --> P2["AllowAssumeLabRoles (customer managed)"]
    P2 -->|sts:AssumeRole + MFA| R1["ReadOnlyRole: everyday use"]
    P2 -->|sts:AssumeRole + MFA| R2["AdminRole: changes only"]
    P2 -->|sts:AssumeRole + MFA| R3["AuditRole: security reviews"]
    ROOT["Root user: MFA, no access keys"] -.->|break-glass only| ACC[("AWS account")]
```

**What I built**
- **Password policy:** 14+ characters, all character types, reuse prevention, no forced expiry (in line with NIST SP 800-63B guidance)
- **Three roles**, each trusting only this account and **requiring MFA** in the trust policy: `ReadOnlyRole` (`ReadOnlyAccess`), `AdminRole` (`AdministratorAccess`), `AuditRole` (`SecurityAudit`)
- **`AllowAssumeLabRoles`:** the only permission the group has, `sts:AssumeRole` on those three roles
- **`ForceMFA`:** based on AWS's example policy, denies everything unless signed in with MFA
- **Group-based permissions only:** nothing attached directly to the user (CIS 1.15)
- **Removed standing admin access:** deleted the original `Admins` group after testing role switching
- **IAM Access Analyzer** (external access, free): **0 findings**

**Evidence**

| Test | Expected | Result |
|---|---|---|
| `ReadOnlyRole` creates an S3 bucket | Denied | ✅ |
| `ReadOnlyRole` views EC2 | Allowed | ✅ |
| `AdminRole` creates an S3 bucket | Allowed | ✅ |
| Plain IAM user (no role) opens IAM → Roles | Denied | ✅ |
| Policy Simulator: `ReadOnlyRole` → `iam:CreateUser` / `s3:DeleteBucket` | Denied | ✅ |
| Credential report: root and IAM user | MFA on, no access keys | ✅ |

</details>

<details>
<summary><b>Phase 2: Logging & custom detections</b></summary>

**Goal:** record everything and get alerted about suspicious activity within minutes.

- **CloudTrail:** multi-Region trail, **SSE-KMS encrypted** with a customer managed key, **log file validation** on, management events (read and write)
- **GuardDuty and Security Hub CSPM aren't available on the AWS Free plan**, so instead of upgrading I **built my own detections** with CloudTrail → EventBridge → SNS → email

| Detection rule | Region | Catches | MITRE ATT&CK |
|---|---|---|---|
| `root-activity` | us-east-1 | Any root sign-in or API call | T1078.004 Valid Accounts: Cloud Accounts |
| `iam-changes` | us-east-1 | New users/keys/roles, policy attachments, password resets, MFA removal | T1098 Account Manipulation · T1136.003 Create Cloud Account |
| `failed-signin` (×2) | us-east-1 + Sydney | Failed console sign-ins | T1110 Brute Force |
| `cloudtrail-tampering` | Sydney | `StopLogging`, `DeleteTrail`, `UpdateTrail`, `PutEventSelectors` | T1562.008 Disable or Modify Cloud Logs |
| `network-changes` | Sydney | Security group, NACL, route, IGW and flow log changes | T1562.007 Disable or Modify Cloud Firewall |

**Every rule was tested**: creating and deleting a test user, a wrong-password sign-in, a root sign-in, stopping and restarting the trail, and opening SSH on a security group. Each produced an email alert.

**Investigation practice:** traced my own `AssumeRole`, `ConsoleLogin` (confirming `"MFAUsed": "Yes"`) and `CreateUser` events in CloudTrail to see who did what, from where, and through which role.

</details>

<details>
<summary><b>Phase 3: Secure network</b></summary>

**Goal:** sensitive workloads have no route to or from the internet.

- VPC with **2 public + 2 private subnets** across 2 Availability Zones
- **Private route table has no `0.0.0.0/0` route**, so private subnets can't reach the internet and the internet can't reach them
- **Auto-assign public IPv4 turned off** on every subnet
- **Free S3 Gateway endpoint**, so private subnets reach S3 without the internet
- **Default security group stripped of all rules** (CIS best practice)
- **App security group:** **no inbound rules at all**, HTTPS outbound only
- **Network ACL** (second firewall layer): explicitly **denies SSH (22) and RDP (3389)** from the internet, evaluated before the allow rule
- **VPC Flow Logs** (all traffic) to a dedicated, private, encrypted S3 bucket
- **No NAT gateway and no public IPs**: more secure *and* cheaper

</details>

<details>
<summary><b>Phase 4: Secure workload</b></summary>

**Goal:** a server that's fully private and still securely manageable.

- **EC2 in a private subnet:** no public IP, **no SSH key pair at all**, connected only through **AWS Systems Manager Session Manager** over private **interface VPC endpoints**
- **IMDSv2 required** (hop limit 1), which blocks the SSRF technique used to steal instance credentials
- **EBS encryption by default** turned on for the Region
- **Instance role** with `AmazonSSMManagedInstanceCore` plus a custom policy allowing **one bucket only**: list, get and put (no delete)
- **S3 data bucket:** SSE-KMS with a customer managed key, versioning, public access blocked, **bucket policy denying non-HTTPS requests**
- **KMS key policy *and* IAM policy must both allow access** (defence in depth)

**Evidence (run inside the server through Session Manager)**

| Test | Expected | Result |
|---|---|---|
| `curl https://www.google.com` | Times out: no internet | ✅ |
| IMDSv1 metadata request | `401`: blocked | ✅ |
| IMDSv2 request | Shows the instance role | ✅ |
| Upload to the app bucket | Works through the S3 gateway endpoint | ✅ |
| List all buckets | `AccessDenied`: least privilege | ✅ |
| Access the bucket over plain HTTP | `AccessDenied`: HTTPS enforced | ✅ |
| Object encryption in the console | SSE-KMS with my key | ✅ |
| Flow logs | Server → endpoints on port 443 = `ACCEPT` | ✅ |

</details>

<details>
<summary><b>Phase 5: Everything as Terraform + CI security scanning</b></summary>

**Goal:** the whole environment is code, reviewed and scanned automatically.

**5A: Foundations and network**
- Terraform runs on **short-lived `aws login` credentials** from the MFA-protected `AdminRole`, so **no access keys** were created
- **Remote state** in an S3 bucket with versioning, encryption, blocked public access and **native S3 state locking** (`use_lockfile`, no DynamoDB)
- Rebuilt the Phase 3 network (26 resources) alongside the console version, then retired the console copy
- **Checkov:** 12 findings, with 1 fixed (lifecycle rule) and 11 accepted with written reasons
- **Drift test:** an SSH rule added in the console was detected and removed by Terraform (after I declared `ingress = []`; see mistakes below)

**5B: Detections as code**
- 6 rules + 2 SNS topics across **two Regions from one file**, using the AWS provider v6 per-resource `region` argument and `for_each`
- **SNS topic policy** allows only this account's `tf-secure-*` EventBridge rules to publish (confused-deputy protection)
- Alert email kept in a **git-ignored `terraform.tfvars`**, with a `.example` template committed instead
- Retired the console-built rules, so Terraform is the single source of truth

**5C: Workload as code**
- KMS key (**automatic rotation**), encrypted S3 bucket, least-privilege instance role, hardened EC2
- **Cost control in code:** the paid SSM endpoints sit behind an `enable_ssm_endpoints` switch (off by default)
- Server always uses the latest Amazon Linux 2023 image, with `ignore_changes = [ami]` so it isn't rebuilt on every image release

**5D: CI pipeline**
- **GitHub Actions** runs `terraform fmt -check`, `terraform validate` and **Checkov** on every push and pull request
- **No AWS credentials in GitHub.** The pipeline only reads code (`permissions: contents: read`), and deployment stays manual from an MFA-protected role
- **Proved it works:** a test pull request that enabled public IPs on a subnet was **rejected by Checkov** and closed without merging

</details>

<details>
<summary><b>Phase 6: Attack simulation & incident response (in progress)</b></summary>

**Goal:** attack my own environment, then respond like a SOC analyst, following the **NIST SP 800-61** lifecycle: detect → analyse → contain → eradicate → recover → lessons learned.

| Incident | Simulated attack | Detected by | Status |
|---|---|---|---|
| [IR-001](incident-reports/IR-001-leaked-access-key.md) | **Leaked IAM access key** used for reconnaissance and a backdoor attempt | `tf-secure-iam-changes` | ✅ Closed |
| IR-002 | Firewall opened to the internet | `tf-secure-network-changes` → Terraform auto-fix | ⬜ Planned |
| IR-003 | Audit log tampering (CloudTrail stopped) | `tf-secure-cloudtrail-tampering` | ⬜ Planned |

**IR-001 in brief**
- **Attack:** created a test user with an access key (the "leak"), then used it like an attacker would: `GetCallerIdentity`, then `ListBuckets`, `ListUsers` and `DescribeInstances`, then a **backdoor `CreateUser`** attempt
- **Detection:** email alerts for `CreateUser` and `CreateAccessKey` within minutes
- **Investigation:** CloudTrail Event history filtered by the access key ID, in **both Regions**; identified who, from where, what was tried, and mapped each call to MITRE ATT&CK
- **Containment:** deactivated the key → attached `AWSDenyAll` → **verified** the key failed → exported evidence → deleted the key and user → checked for persistence
- **Impact:** none. Least privilege meant every attacker action except the identity check was denied
- **Gap found:** read-only reconnaissance (`List*`, `Describe*`) triggered **no alert** and was only visible by searching CloudTrail. Added as an improvement item.

</details>

---

## 5. Critical mistakes I made and how I fixed them

These are the real problems I ran into. Finding the root cause of each taught me more than the parts that worked first time.

### 🔴 1. Terraform credentials expired in the middle of `terraform apply`
- **What happened:** my short-lived role session expired while Terraform was creating a resource. AWS created it, but Terraform **couldn't save its state** and left a **stale lock** on the state file.
- **Why it matters:** if state doesn't match reality, Terraform can try to recreate or delete things on the next run.
- **Fix:** logged in again, confirmed the lock belonged to my own failed run, removed it with `terraform force-unlock <LOCK_ID>`, uploaded the backup with `terraform state push errored.tfstate`, then checked with `terraform plan` → **No changes**.
- **Lesson:** log in fresh before long applies. Know how Terraform state and locking work *before* you need them.

### 🔴 2. Terraform didn't detect an SSH rule added by hand
- **What happened:** during a drift test I opened SSH on a Terraform-managed security group in the console. `terraform plan` said **"No changes."**
- **Root cause:** my code never mentioned inbound rules, and **Terraform only manages what you declare**.
- **Fix:** added `ingress = []` to declare "no inbound rules allowed". Terraform then detected the SSH rule and removed it.
- **Lesson:** infrastructure as code only protects you if your intent is written down explicitly. Silence isn't a security control.

### 🔴 3. Nearly committed my real email to a public repo
- **What happened:** I typed my real alert email into `terraform.tfvars.example`, the template that *is* committed, instead of the git-ignored `terraform.tfvars`.
- **Fix:** caught it **before committing** (confirmed with `git log -S`), moved the real value into the git-ignored file, restored the placeholder, and checked with `git check-ignore`.
- **Lesson:** keep anything personal or secret in git-ignored files, and check `git status` before every commit.

### 🔴 4. Couldn't use GuardDuty or Security Hub on the Free plan
- **What happened:** GuardDuty kept saying "complete your account setup." Neither GuardDuty nor Security Hub CSPM is available on the AWS Free plan.
- **Fix:** instead of upgrading, I **built my own detections** with CloudTrail, EventBridge and SNS, mapped to MITRE ATT&CK.
- **Lesson:** knowing how detections work underneath matters more than switching on a managed service, and it turned into stronger portfolio work.

### 🔴 5. Detections didn't see root and IAM events
- **What happened:** my rules lived in Sydney, but **root sign-ins and IAM events are delivered in `us-east-1`**, and EventBridge rules only see events in their own Region.
- **Fix:** put the root, IAM and sign-in rules in `us-east-1`, and the failed sign-in rule in both Regions (IAM user sign-ins can be recorded in either).
- **Lesson:** for global services, *where* an event is recorded matters as much as *what* the event is.

### 🟠 6. Tried to switch roles while signed in as root
- **What happened:** the "Switch role" option was missing. I was signed in as **root**, and root can't assume IAM roles.
- **Fix:** signed in through the IAM user sign-in URL. The console header shows `username @ account` for an IAM user, but only the account for root.
- **Lesson:** always check *which identity* you're using before blaming permissions.

### 🟠 7. Created an IAM user with no console password, then nearly locked it out
- **What happened:** I created my IAM user without console access. When I added a password, the default "must reset at next sign-in" would have failed, because my `ForceMFA` policy blocks that first-sign-in reset.
- **Fix:** set the password myself and **unticked "must reset"**, then assigned MFA.
- **Lesson:** a strict policy can block the very steps needed to comply with it. Test the onboarding path.

### 🟠 8. Picked the wrong SNS topic type
- **What happened:** the only subscription protocol offered was Amazon SQS. I'd created a **FIFO** topic, and FIFO topics can't send emails.
- **Fix:** deleted it and created a **Standard** topic (the type can't be changed after creation).

### 🟡 Other things I hit and fixed
- **Accidentally created two VPCs:** identified the one to keep by checking which held the flow log, NACL and security groups, then deleted the other.
- **"Permission denied" writing a file in Session Manager:** sessions start in a system folder (`/usr/bin`); fixed with `cd ~`.
- **Flow log file had no server traffic:** I'd opened a file written before the server existed; sorted by *Last modified* to find the right time window.
- **`winget` and `checkov` "not recognized" on Windows:** installed Terraform and the AWS CLI manually and added them to PATH; ran Checkov as `python -m checkov.main`.
- **Checkov false positives:** it flagged my NACL "allow all" rule without seeing that my deny rules (lower numbers) are evaluated first, and flagged `Resource: "*"` in a **KMS key policy**, where `*` means "this key only". Documented both with `#checkov:skip` reasons rather than blindly "fixing" them.

### The most important lesson
**Test access before removing it.** I confirmed every role switch worked *before* deleting my admin group, kept root as a break-glass account, and tested every detection rule instead of assuming it worked. Every control in this project has evidence behind it.

---

## 6. Design decisions & trade-offs

| Decision | Why | In production I'd… |
|---|---|---|
| **IAM user + roles** instead of IAM Identity Center | Giving Identity Center users account access needs AWS Organizations, which would move the account off the Free plan | Use IAM Identity Center with Organizations and permission sets |
| **Custom EventBridge detections** instead of GuardDuty / Security Hub | Not available on the Free plan; also good for learning how detections work | Run both: GuardDuty for managed threat intel, custom rules for organisation-specific alerts |
| **No NAT gateway** | Expensive, and the private server only needs AWS services | Use NAT or a proxy if workloads need internet egress |
| **SSM endpoints behind an on/off switch** | They're billed hourly | Keep them always on |
| **IAM and CloudTrail stay console-managed** | A bad Terraform change to your own access could lock you out ("foundation layer") | Manage them in a separate Terraform stack with tighter review |
| **SSE-S3 for log buckets, SSE-KMS for app data** | Avoid an extra KMS key cost for logs | Use KMS everywhere, with centralised logging in a separate account |
| **S3 data events not logged** | They cost extra | Enable data events for sensitive buckets |
| **Checkov skips with written reasons** | Some findings were false positives or accepted lab trade-offs | Review exceptions regularly and track them in a risk register |

---

## 7. Security frameworks mapping

### CIS AWS Foundations Benchmark (selected controls)
| Control | Description | Status |
|---|---|---|
| 1.4 | No root user access keys | ✅ |
| 1.5 | MFA enabled for root | ✅ |
| 1.7 | Eliminate use of root for daily tasks | ✅ |
| 1.8 / 1.9 | Password length ≥ 14 / prevent reuse | ✅ |
| 1.10 | MFA for all IAM users with a console password | ✅ |
| 1.15 | IAM users get permissions only through groups | ✅ |
| 1.20 | IAM Access Analyzer enabled | ⚠️ Sydney only |
| 3.x | CloudTrail multi-Region, log validation, KMS encryption | ✅ |
| 5.x | Default security group restricts all traffic; no admin ports open to `0.0.0.0/0` | ✅ |

> Control numbers are from CIS v3.0. They were checked by hand, because Security Hub isn't available on the Free plan.

### MITRE ATT&CK (detections)
T1078.004 · T1098 · T1136.003 · T1110 · T1562.007 · T1562.008 (see Phase 2).

### CompTIA Security+ (SY0-701) concepts applied
Least privilege, separation of duties, MFA, defence in depth, network segmentation, encryption at rest and in transit, key management, logging and monitoring, change and configuration management, and secure baselines.

---

## 8. Repository structure

```
AWS-Secure-Infrastructure/
├── README.md
├── .gitignore                      # blocks state files, tfvars, credentials, keys
├── incident-reports/
│   └── IR-001-leaked-access-key.md   # simulated leaked access key (NIST SP 800-61 format)
├── .github/
│   └── workflows/
│       └── security-scan.yml       # fmt + validate + Checkov on every push / PR
├── terraform/
│   ├── versions.tf                 # Terraform/provider versions + S3 remote state
│   ├── providers.tf                # AWS provider, default tags, account lookup
│   ├── variables.tf                # region, prefix, CIDR, alert email, endpoint switch
│   ├── network.tf                  # VPC, subnets, routes, endpoints, SGs, NACL, flow logs
│   ├── detections.tf               # SNS + EventBridge rules in 2 Regions
│   ├── workload.tf                 # KMS, S3, IAM role, SSM endpoints, EC2
│   ├── outputs.tf
│   ├── terraform.tfvars.example    # template (real terraform.tfvars is git-ignored)
│   └── .terraform.lock.hcl         # pinned provider versions
└── images/                         # screenshots (sensitive details blurred)
```

**Never committed:** `*.tfstate`, `.terraform/`, `terraform.tfvars`, credential reports, keys.

---

## 9. How to deploy it yourself

**Prerequisites:** Terraform ≥ 1.11, AWS CLI ≥ 2.32, an AWS role with admin rights, and an S3 bucket for state (update the `backend "s3"` block in `versions.tf`).

```bash
# 1. Sign in with short-lived credentials (no access keys)
aws login --profile <your-profile>

# 2. Set your alert email (this file is git-ignored)
cd terraform
cp terraform.tfvars.example terraform.tfvars   # then edit the email

# 3. Build
terraform init
terraform plan
terraform apply                                 # confirm the SNS subscription emails

# 4. Use the private server (turns on the paid SSM endpoints)
terraform apply -var="enable_ssm_endpoints=true"

# 5. Save money when finished
terraform apply                                 # endpoints off
# 6. Remove everything
terraform destroy
```

---

## 10. Cost

Built to fit the AWS Free plan and its credits.

| Item | Cost |
|---|---|
| VPC, subnets, security groups, NACLs, S3 gateway endpoint, IAM | Free |
| CloudTrail (first trail, management events) | Free (tiny S3 storage) |
| EventBridge + SNS email at this volume | Within free allowances |
| EC2 `t3.micro` | Free-tier eligible |
| KMS customer managed keys | Small monthly charge per key |
| SSM interface endpoints | Hourly, so **switched off when not in use** |
| NAT gateway, GuardDuty, Security Hub | Not used |

---

## 11. What I'd do next / in production

- **Finish Phase 6:** IR-002 (firewall opened to the internet) and IR-003 (CloudTrail tampering)
- **Act on IR-001's findings:** alert on repeated `AccessDenied` errors, block access key creation for human users, enable GitHub secret scanning and push protection
- Move to **AWS Organizations + IAM Identity Center**, with a separate log-archive account
- Turn on **GuardDuty, Security Hub CSPM and AWS Config** with a paid plan
- **Pin GitHub Actions to commit SHAs** and add Dependabot updates
- Use **OIDC from GitHub Actions to AWS** for automated `terraform plan` on pull requests, still with no stored keys
- Send alerts to **Slack or a ticketing system** with formatted messages instead of raw JSON emails

---

## 12. References

- [AWS root user best practices](https://docs.aws.amazon.com/IAM/latest/UserGuide/root-user-best-practices.html)
- [Switch from a user to an IAM role (console)](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_switch-role-console.html)
- [Example policy: MFA-authenticated users manage their own credentials](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_examples_aws_my-sec-creds-self-manage.html)
- [IAM Access Analyzer](https://docs.aws.amazon.com/IAM/latest/UserGuide/what-is-access-analyzer.html)
- [Configure access to AWS accounts (IAM Identity Center)](https://docs.aws.amazon.com/singlesignon/latest/userguide/manage-your-accounts.html)
- [AWS Management Console sign-in events (CloudTrail)](https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-event-reference-aws-console-sign-in-events.html)
- [Amazon S3 bucket permissions for VPC flow logs](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs-s3-permissions.html)
- [Login for AWS local development using console credentials](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sign-in.html)
- [Terraform AWS provider 6.0](https://www.hashicorp.com/blog/terraform-aws-provider-6-0-now-generally-available)
- [MITRE ATT&CK: Cloud matrix](https://attack.mitre.org/matrices/enterprise/cloud/)
