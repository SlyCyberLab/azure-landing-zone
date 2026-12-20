# Azure Landing Zone

A secure Azure foundation built with Terraform and deployed through GitHub Actions. Every change is planned, scanned, and applied by a pipeline that logs in with OIDC. No stored secrets.

Built after counting the skills in 100 cloud job postings: networking, monitoring, Entra ID, backup, IaC, RBAC, CI/CD, and cost control. The hands-on labs behind it are in [azure-labs](https://github.com/SlyCyberLab/azure-labs).

## What it builds

- Hub-and-spoke network with NSGs (one hub, two spokes)
- Storage with no public access, reached through a private endpoint and private DNS
- Azure Policy guardrails: required tag, allowed region, no public storage
- Ubuntu VM with no public IP, SSH key only, and a managed identity with a read-only role
- Log Analytics for storage logs, queried with KQL
- Azure Backup (daily, 7 days) and a $20 monthly budget with alerts
- Remote Terraform state with Entra authentication, no keys

```mermaid
flowchart LR
  A["Pull request"] --> B["Format, Trivy scan, validate"]
  B --> C["Plan (OIDC login)"]
  C --> D{"Merge to main"}
  D --> E["Apply"]
```

## Proof

**Both spokes peer with the hub.** Spokes do not peer with each other.

![VNet peerings](docs/images/03-peerings.png)

**Storage locked down.** TLS 1.2, shared keys off, anonymous access off, public network access disabled.

![Storage security settings](docs/images/04-storage-secure.png)

**Policy refuses a bad storage account.** West US, no tag, public access on. All three policies blocked it.

![Policy deny](docs/images/02-policy-deny.png)

**Least privilege from inside the VM.** Private DNS resolves to `10.10.1.4`. Read returns 200. Write returns 403.

![Managed identity test](docs/images/07-managed-identity.png)

**Blocked requests are logged.** Access from outside the network returned 403 and shows up in Log Analytics.

![KQL logs](docs/images/06-kql-logs.png)

**VM protected by the daily backup policy.** Status Healthy.

![Backup item](docs/images/08-backup.png)

**Budget alerts at 50%, 90% actual and 100% forecast.**

![Budget](docs/images/05-budget.png)

**Pipeline passes both jobs on every pull request.**

![Pipeline checks](docs/images/09-pipeline.png)

**Merge to main applies the change with nobody at the keyboard.**

![Deploy run](docs/images/10-deploy.png)

**Direct pushes to main are rejected, admin included.**

![Protected main](docs/images/11-protected.png)

## Problems I hit

| Problem | Cause | Fix |
|---|---|---|
| Private endpoint resolved but timed out | Peering is not transitive. App spoke had no path to the data spoke | Moved the endpoint into the hub |
| Trivy failed the build (AZU-0012, AZU-0010) | No firewall default, no Azure services bypass | `default_action = "Deny"` and `bypass = ["AzureServices"]` |
| OIDC login failed (AADSTS700213) | GitHub puts owner and repo IDs in the token subject | Recreated both federated credentials with the ID form |
| State storage returned 403 to the runner | Firewall rule needed time to apply | Retry loop instead of a fixed wait |
| Account IDs visible in public logs | Stored as variables, which are not masked | Moved to GitHub secrets |
| Admin push to main went through | Admin enforcement was off | Turned it on, push rejected with GH006 |

## Known limits

- Pipeline identity has broad roles on the subscription. A read-only identity for plans is the next step.
- One environment, no required reviewer (solo repo).
- Backup restore and full destroy and rebuild are not tested yet.
- Conditional Access and PIM need paid Entra licenses, so they are out of scope.

## Repository layout

```
.github/workflows/terraform.yml   pipeline
environments/dev/                 calls the modules
modules/                          networking, storage, policy, monitoring, compute, backup
docs/images/                      screenshots
```

## Run it

Create the state storage account and the Entra app registration (federated credentials for pull requests and `main`) by hand first. Then:

```powershell
cd environments/dev
terraform init
terraform plan
```

## Next

Destroy and rebuild from the repo, then migrate a few VMs from my Proxmox homelab into this landing zone.

**Skills:** Terraform, Azure networking, Azure Policy, RBAC and managed identity, Azure Monitor and KQL, Azure Backup, GitHub Actions with OIDC
