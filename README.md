# Azure Landing Zone

A secure Azure foundation that is built and changed only through code. Terraform defines it, GitHub Actions deploys it, and every change gets a plan, a security scan, and a record. No long-lived credentials.

The point: a new workload lands in a network that is already private, governed, logged, backed up, and cost-monitored, with nothing configured by hand. Delete the whole environment and the pipeline brings it back in about 5 minutes (35 resources).

It grew out of two manual labs, private storage and hub-and-spoke networking, in [azure-labs](https://github.com/SlyCyberLab/azure-labs). This repo makes them repeatable.

![Architecture](docs/images/00-architecture.png)

## What it builds

- Hub-and-spoke network with NSGs (one hub, two spokes)
- Storage with no public access, reached through a private endpoint and private DNS
- Azure Policy guardrails: required tag, allowed region, no public storage
- Ubuntu VM with no public IP, SSH key only, and a managed identity with a read-only role
- Log Analytics for storage logs, queried with KQL
- Azure Backup (daily, 7 days) and a $20 monthly budget with alerts (monitored, not enforced)
- Remote Terraform state with Entra authentication, no keys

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

## Destroy and rebuild

I ran `terraform destroy` and removed all 35 resources. Then I merged a pull request. The pipeline planned 35 to add and applied them in about 5 minutes. The backup shows Healthy and the workspace is up.

This proves the infrastructure can be reproduced from code. It does not prove data recovery. The new backup vault starts empty, and old recovery points are not kept. The state storage account and the pipeline's Entra app are created by hand once, so they are not part of the 35 resources.

**Destroy.** `terraform destroy` removed all 35 resources.

![Destroy complete](docs/images/12-destroy.png)

**Plan on the pull request.** Azure was empty, so the pipeline planned 35 to add.

![Plan on the pull request](docs/images/13-rebuild-plan.png)

**Apply on merge.** 35 added, 0 changed, 0 destroyed.

![Apply on merge](docs/images/14-rebuild-apply.png)

**Resource group after the rebuild.** Everything is back in the portal.

![Resource group after the rebuild](docs/images/15-rebuild-verified.png)

## Problems I hit

| Problem | Cause | Fix |
|---|---|---|
| Private endpoint resolved but timed out | Peering is not transitive. App spoke had no path to the data spoke | Moved the endpoint into the hub |
| Trivy failed the build (AZU-0012, AZU-0010) | No firewall default, no Azure services bypass | `default_action = "Deny"` and `bypass = ["AzureServices"]` |
| OIDC login failed (AADSTS700213) | GitHub puts owner and repo IDs in the token subject | Recreated both federated credentials with the ID form |
| State storage returned 403 to the runner | Firewall rule needed time to apply | Retry loop instead of a fixed wait |
| Account IDs visible in public logs | Stored as variables, which are not masked. They are identifiers, not credentials | Moved to GitHub secrets so they stay out of public logs |
| Admin push to main went through | Admin enforcement was off | Turned it on, push rejected with GH006 |
| Rebuild would have failed on the workspace name | Azure keeps a deleted Log Analytics workspace name for 14 days | `permanently_delete_on_destroy = true` in the provider |
| Backup vault could not be destroyed cleanly | Protected items and soft delete block the delete | `purge_protected_items_from_vault_on_destroy = true` and stop protection on destroy |

## Known limits

- Pipeline identity has broad roles on the subscription. A read-only identity for plans is the next step.
- One environment, no required reviewer (solo repo).
- Backup restore is not tested. After the rebuild the vault starts empty, so old restore points are gone.
- Conditional Access and PIM need paid Entra licenses, so they are out of scope.

## Repository layout

```
.github/workflows/terraform.yml   pipeline
environments/dev/                 calls the modules
modules/                          networking, storage, policy, monitoring, compute, backup
docs/images/                      screenshots and architecture diagram
```

## Run it

Two things are created by hand once, and are not part of the 35 resources Terraform manages: the state storage account, and the Entra app registration with its federated credentials (one for pull requests, one for `main`). Then:

```powershell
cd environments/dev
terraform init
terraform plan
```

## Next: self-service VM requests

Phase two builds on this foundation. A GitHub issue form collects VM size, operating system, owner, and how long it is needed. A workflow opens the pull request with a monthly, quarterly, and yearly cost estimate. A manager approves it, a protected environment adds a second approval, and the pipeline builds the VM.

The form never asks for region, subnet, or public IP. The landing zone decides those.

## Skills demonstrated

- **Infrastructure as Code:** Terraform modules, remote state with Entra authentication
- **Azure networking:** hub-and-spoke, peering, NSGs, private endpoints, private DNS
- **Governance and cost monitoring:** Azure Policy, tagging, budget alerts
- **Identity and access:** managed identity, RBAC, least privilege, OIDC federation
- **Monitoring and recovery:** Log Analytics with KQL, Azure Backup, tested rebuild
- **CI/CD:** GitHub Actions, Trivy scanning, protected branch
