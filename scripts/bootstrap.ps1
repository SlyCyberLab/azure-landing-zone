# bootstrap.ps1
# Creates the parts Terraform does not manage. Run it once in a fresh tenant.
# Needs: az and gh signed in, Owner on the subscription, admin on the repo.
param(
  [Parameter(Mandatory)][string]$StateAccount,  # 3-24 lowercase letters or digits, globally unique
  [Parameter(Mandatory)][string]$AlertEmail,
  [Parameter(Mandatory)][string]$Approver,      # second GitHub account that owns requests/
  [string]$Owner = "SlyCyberLab",
  [string]$Repo = "azure-landing-zone",
  [string]$Location = "swedencentral",          # keep it away from GitHub runner regions
  [string]$SshPublicKeyPath = "$HOME\.ssh\id_ed25519.pub"
)

$ErrorActionPreference = "Stop"
function AzCli { az @args; if ($LASTEXITCODE -ne 0) { throw "az failed: $args" } }
function GhCli { gh @args; if ($LASTEXITCODE -ne 0) { throw "gh failed: $args" } }

$tags = "project=azure-labs", "env=lab", "owner=sly"
$sub = AzCli account show --query id -o tsv
$tenant = AzCli account show --query tenantId -o tsv
$rg = "rg-tfstate"
$slug = "$Owner/$Repo"

Write-Host "1/6 State storage"
AzCli group create -n $rg -l $Location --tags $tags -o none
AzCli storage account create -n $StateAccount -g $rg -l $Location --sku Standard_LRS `
  --min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false `
  --default-action Deny --tags $tags -o none
$acctId = AzCli storage account show -n $StateAccount -g $rg --query id -o tsv

# Create the container: grant yourself blob access and open the firewall for your IP, briefly.
$me = AzCli ad signed-in-user show --query id -o tsv
AzCli role assignment create --assignee-object-id $me --assignee-principal-type User `
  --role "Storage Blob Data Contributor" --scope $acctId -o none
$ip = (Invoke-RestMethod https://api.ipify.org).Trim()
AzCli storage account network-rule add -g $rg --account-name $StateAccount --ip-address $ip -o none
$made = $false
for ($i = 1; $i -le 12 -and -not $made; $i++) {
  Start-Sleep -Seconds 15
  $ErrorActionPreference = "Continue"
  az storage container create --account-name $StateAccount -n tfstate --auth-mode login -o none 2>$null
  $ErrorActionPreference = "Stop"
  if ($LASTEXITCODE -eq 0) { $made = $true } else { Write-Host "  waiting for firewall and role ($i of 12)" }
}
AzCli storage account network-rule remove -g $rg --account-name $StateAccount --ip-address $ip -o none
if (-not $made) { throw "Could not create the tfstate container. Run the script again." }

Write-Host "2/6 Entra app and roles"
$appId = AzCli ad app create --display-name sp-landingzone-github --query appId -o tsv
$spId = AzCli ad sp create --id $appId --query id -o tsv
Start-Sleep -Seconds 30   # let the new identity replicate before assigning roles
foreach ($role in "Contributor", "Resource Policy Contributor", "User Access Administrator") {
  AzCli role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
    --role $role --scope "/subscriptions/$sub" -o none
}
AzCli role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
  --role "Storage Blob Data Contributor" --scope $acctId -o none

Write-Host "3/6 Federated credentials"
$repoId = GhCli api "repos/$slug" --jq ".id"
$ownerId = GhCli api "repos/$slug" --jq ".owner.id"
$base = "repo:$Owner@$ownerId/$Repo@$repoId"
$creds = @{
  "github-pull-request"         = "$base`:pull_request"
  "github-main"                 = "$base`:ref:refs/heads/main"
  "github-environment-lab-apply" = "$base`:environment:lab-apply"
}
foreach ($name in $creds.Keys) {
  $file = Join-Path $env:TEMP "fc-$name.json"
  @{ name = $name; issuer = "https://token.actions.githubusercontent.com"
     subject = $creds[$name]; audiences = @("api://AzureADTokenExchange") } |
    ConvertTo-Json | Set-Content $file -Encoding ascii
  AzCli ad app federated-credential create --id $appId --parameters "@$file" -o none
  Remove-Item $file
}

Write-Host "4/6 GitHub secrets, label, approver"
GhCli secret set AZURE_CLIENT_ID --repo $slug --body $appId
GhCli secret set AZURE_TENANT_ID --repo $slug --body $tenant
GhCli secret set AZURE_SUBSCRIPTION_ID --repo $slug --body $sub
GhCli secret set ALERT_EMAIL --repo $slug --body $AlertEmail
GhCli secret set SSH_PUBLIC_KEY --repo $slug --body (Get-Content $SshPublicKeyPath -Raw)
$ErrorActionPreference = "Continue"
gh label create vm-request --repo $slug --color 1D76DB --description "Self-service VM request" 2>$null
$ErrorActionPreference = "Stop"
GhCli api -X PUT "repos/$slug/collaborators/$Approver" -f permission=push --silent

Write-Host "5/6 Environment lab-apply"
$ownerUserId = GhCli api "users/$Owner" --jq ".id"
$envFile = Join-Path $env:TEMP "env.json"
@{ reviewers = @(@{ type = "User"; id = [int]$ownerUserId }) } | ConvertTo-Json -Depth 5 | Set-Content $envFile -Encoding ascii
GhCli api -X PUT "repos/$slug/environments/lab-apply" --input $envFile --silent
Remove-Item $envFile

Write-Host "6/6 Branch protection on main"
$bpFile = Join-Path $env:TEMP "bp.json"
@{
  required_status_checks = @{ strict = $true; contexts = @("checks", "terraform") }
  enforce_admins = $true
  required_pull_request_reviews = @{
    required_approving_review_count = 0
    require_code_owner_reviews = $true
    dismiss_stale_reviews = $true
  }
  restrictions = $null
} | ConvertTo-Json -Depth 5 | Set-Content $bpFile -Encoding ascii
GhCli api -X PUT "repos/$slug/branches/main/protection" --input $bpFile --silent
Remove-Item $bpFile

Write-Host ""
Write-Host "Done. Three steps are left by hand:"
Write-Host "  1. Replace slytfstate02 with $StateAccount in environments/dev/versions.tf and .github/workflows/terraform.yml, then open a PR."
Write-Host "  2. Run: gh secret set REQUEST_BOT_TOKEN --repo $slug   (fine-grained token: Contents, Pull requests, Issues read and write)"
Write-Host "  3. Sign in as $Approver and accept the repository invitation."
