# Azure Landing Zone

A secure Azure foundation that is built and changed only through code. Terraform defines it, GitHub Actions deploys it, and every change gets a plan, a security scan, and a record. No long-lived Azure credentials.

The point: a new workload lands in a network that is already private, governed, logged, backed up, and cost-monitored, with nothing configured by hand. Delete the whole environment and the pipeline brings it back in about 5 minutes (35 resources). On top of that, a VM is requested with a form, approved by a person, and built by the pipeline.

It grew out of two manual labs, private storage and hub-and-spoke networking, in [azure-labs](https://github.com/SlyCyberLab/azure-labs). This repo makes them repeatable.

![Architecture](docs/images/00-architecture.png)

## What it builds

- Hub-and-spoke network with NSGs (one hub, two spokes)
- Storage with no public access, reached through a private endpoint and private DNS
- Azure Policy guardrails: required tag, allowed region, no public storage
- Ubuntu VMs with no public IP, SSH key only, and a managed identity with a read-only role. One small file in `requests/` per VM
- Log Analytics for storage logs, queried with KQL
- Azure Backup (daily, 7 days) and a $20 monthly budget with alerts (monitored, not enforced)
- Remote Terraform state with Entra authentication, no keys
- Self-service VM requests with a cost estimate, two approvals, and automatic expiry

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

## Self-service VM requests

Someone who needs a VM fills in a form. Nobody edits Terraform. The form does not ask for region, subnet, or public IP, because the landing zone decides those.

1. An issue form collects name, size, operating system, and days needed.
2. A workflow checks the answers again in code, writes `requests/<name>.json`, and opens a pull request.
3. The pull request gets a cost estimate: per month, quarter, and year, and the cost until expiry.
4. A manager approves the pull request. A code owner rule makes this required for anything in `requests/`.
5. After the merge, the apply job waits at a protected environment for a second approval.
6. The VM is built and tagged with who requested it and when it expires.
7. A daily workflow opens a pull request to remove expired VMs. It needs the same two approvals.

**The request form.**

![Issue form](docs/images/16-issue-form.png)

**The issue becomes a pull request.** The bot comments with the link.

![Issue to pull request](docs/images/18-issue-to-pr.png)

**Cost estimate on the pull request.** $0.06 an hour, about $44 a month, $10 for the 7 days requested.

![Cost comment](docs/images/17-cost-comment.png)

**What the reviewer sees.** One small file: name, size, owner, expiry date.

![Request file](docs/images/22-request-file.png)

**Merging is blocked until the manager approves.**

![Review required](docs/images/19-review-required.png)

**Manager approval.** Checks green, one approval, merge allowed.

![Approved](docs/images/23-approved.png)

**Second gate.** The apply job waits for the `lab-apply` environment to be approved.

![Deploy gate](docs/images/20-deploy-gate.png)

**Deploy approved.** All three jobs ran: checks, plan, apply.

![Deploy approved](docs/images/21-deploy-approved.png)

**The VM exists.** Tags show who requested it and when it expires.

![VM created](docs/images/24-vm-created.png)

**Expiry opens its own pull request.** A scheduled workflow found a request past its date.

![Expiry pull request](docs/images/25-expiry-pr.png)

**The expired VM is removed.** 4 resources destroyed, after the same two approvals.

![Expired VM destroyed](docs/images/27-expired-destroyed.png)

## Problems I hit

| Problem | Cause | Fix |
|---|---|---|
| Private endpoint resolved but timed out | Peering is not transitive. App spoke had no path to the data spoke | Moved the endpoint into the hub |
| Trivy failed the build (AZU-0012, AZU-0010) | No firewall default, no Azure services bypass | `default_action = "Deny"` and `bypass = ["AzureServices"]` |
| OIDC login failed (AADSTS700213) | GitHub puts owner and repo IDs in the token subject | Recreated both federated credentials with the ID form |
| Account IDs visible in public logs | Stored as variables, which are not masked. They are identifiers, not credentials | Moved to GitHub secrets so they stay out of public logs |
| Admin push to main went through | Admin enforcement was off | Turned it on, push rejected with GH006 |
| Rebuild would have failed on the workspace name | Azure keeps a deleted Log Analytics workspace name for 14 days | `permanently_delete_on_destroy = true` in the provider |
| Backup vault could not be destroyed cleanly | Protected items and soft delete block the delete | `purge_protected_items_from_vault_on_destroy = true` and stop protection on destroy |
| State storage returned 403 to the runner, on some runs only | IP firewall rules have no effect when the runner is in the same Azure region as the storage account | Moved the state storage to Sweden Central |
| 403 on `terraform init` right after the firewall check passed | Azure applies a new rule to its servers at different times | Wait for five good checks in a row, and retry init |
| Pull requests opened by the request workflow ran no checks | GitHub does not start workflows from events made with the default token | The request workflow uses a fine-grained token limited to this repo |
| A merged VM request would not have been applied | The push trigger watched some folders, not `requests/` | Added `requests/**` to the trigger |
| Cost comment failed once | The Azure price API returned 429 | Retry with a wait |

## Known limits

- Pipeline identity has broad roles on the subscription. A read-only identity for plans is the next step.
- Both approvers are my own GitHub accounts, so this shows the flow, not separation of duties. A repo admin can also bypass the environment rule.
- The request workflow uses a fine-grained GitHub token, valid 90 days, limited to this repo. It can touch GitHub only, not Azure.
- The apply job plans again before it applies. It does not reuse the reviewed plan file, because a plan file kept as an artifact in a public repo could expose values.
- Backup restore is not tested. After the rebuild the vault starts empty, so old restore points are gone.
- Conditional Access and PIM need paid Entra licenses, so they are out of scope.
- `scripts/bootstrap.ps1` has not been run in a fresh tenant yet.

## Repository layout

```
.github/ISSUE_TEMPLATE/vm-request.yml   the request form
.github/workflows/                      terraform, vm-request, vm-cost, vm-expire
.github/scripts/                        request validation, cost estimate, expiry
.github/CODEOWNERS                      manager approval for requests/
environments/dev/                       calls the modules
modules/                                networking, storage, policy, monitoring, compute, backup
scripts/bootstrap.ps1                   creates the hand-made parts in a new tenant
requests/                               one JSON file per VM
docs/images/                            screenshots and architecture diagram
```

## Run it

Some parts are made by hand once, because Terraform cannot manage its own state or its own login. `scripts/bootstrap.ps1` creates them in a fresh tenant:

- The state storage account, in a region away from GitHub's runners
- The Entra app registration with three federated credentials: pull requests, `main`, and the `lab-apply` environment
- The GitHub secrets, the `vm-request` label, and the `lab-apply` environment with a required reviewer
- Branch protection on `main`, and a second GitHub account as code owner of `requests/`

```powershell
./scripts/bootstrap.ps1 -StateAccount <unique-name> -AlertEmail <you@example.com> -Approver <second-github-account>
```

Three steps stay manual, and the script prints them: change the state account name in `versions.tf` and the workflow, add the `REQUEST_BOT_TOKEN` token, and accept the invitation from the second account. Then open a PR and approve the apply.

## Skills demonstrated

- **Infrastructure as Code:** Terraform modules, remote state with Entra authentication, data-driven resources
- **Azure networking:** hub-and-spoke, peering, NSGs, private endpoints, private DNS
- **Governance and cost:** Azure Policy, tagging, budget alerts, cost estimate from the Azure Retail Prices API
- **Identity and access:** managed identity, RBAC, least privilege, OIDC federation
- **Monitoring and recovery:** Log Analytics with KQL, Azure Backup, tested rebuild
- **CI/CD and change control:** GitHub Actions, Trivy scanning, protected branch, CODEOWNERS, protected environments, scheduled workflows
