# Groundwork — Ameciclo Infrastructure

Cloud infrastructure for Ameciclo: **Terraform + Azure + Coolify**.

A single Azure VM runs [Coolify](https://coolify.io), which manages Dockerized applications (currently Strapi). Persistent state — PostgreSQL and media — lives in managed Azure services so the VM is essentially stateless and can be replaced without data loss.

## Quick start

```bash
cd infrastructure/terraform
terraform init
terraform plan

# A new VM provisions itself with Coolify via cloud-init (~5-10 min after terraform apply)
# Coolify UI: https://coolify.az.ameciclo.org
ssh azureuser@$(terraform output -raw coolify_public_ip)
```

## What gets deployed

### Azure (managed by Terraform, in `infrastructure/terraform/`)

- **Virtual Network** — `10.10.0.0/16`, with VM subnet `10.10.1.0/24` and database subnet `10.10.2.0/24`
- **PostgreSQL Flexible Server** — private (VNet-only), with databases for `strapi`, `atlas`, `ameciclo`
- **VM** — Ubuntu 22.04 LTS, Standard_B4as_v2 (4 vCPU, 16 GB), self-installs Coolify via cloud-init
- **Blob Storage** — `media`, `backups`, `logs` containers
- **Network Security Group** — 22 / 80 / 443 open, plus port 15432 for the staging Postgres in Coolify, from Cloudflare's IPv4 ranges only

### On the VM (managed by Coolify)

- **Coolify** itself, exposed at `https://coolify.az.ameciclo.org` via its built-in Traefik with Let's Encrypt
- **Strapi** (CMS) — pulled from `ghcr.io/ameciclo/strapi:latest`, exposed at `https://strapi.az.ameciclo.org`. Connects to the Azure Postgres `strapi` database and Azure Blob `media` container.

Atlas is not currently deployed; its database still exists in Azure Postgres and can be used if the app is revived through Coolify.

### Databases and users

Databases are declared in `postgres.tf`. Login roles live in the `db_roles` map in `postgres-roles.tf`: each entry gets a generated password and grants on one database. Roles must always stay declared: removing one makes the next `terraform apply` drop it from the server.

### Extensions

Extensions are declared in `postgres.tf`, in two parts: the `azure.extensions` server parameter (the allow-list) and one `postgresql_extension` per database (`CREATE EXTENSION`, which also needs the tunnel below). Today that is **PostGIS** on the `ameciclo` database.

`azure.extensions` is a single comma-separated list and Terraform sets the whole value, so to add another extension, first read the current list and keep what is in it:

```bash
az postgres flexible-server parameter show -g ameciclo-rg-prod \
  --server-name ameciclo-postgres-pub --name azure.extensions --query value -o tsv
```

The extension has `prevent_destroy`, because dropping it would take the geometry columns with it. To stop managing it, use a [`removed` block](https://developer.hashicorp.com/terraform/language/block/removed) with `destroy = false`.

### When you need the tunnel

By default Terraform reads every resource again (refresh), including the Postgres roles, so a plain `terraform plan` or `apply` needs the tunnel and an AAD token:

```bash
# terminal 1: tunnel (see docs/connecting.md)
az ssh vm -g ameciclo-rg-prod -n ameciclo-coolify-vm -- \
  -N -L 15433:ameciclo-postgres-pub.postgres.database.azure.com:5432

# terminal 2, from infrastructure/terraform
export PGPASSWORD=$(az account get-access-token --resource-type oss-rdbms --query accessToken -o tsv)
terraform apply
terraform output -raw ameciclo_pub_db_password   # a role's password
```

If the change touches no role, grant or extension, `-refresh=false` skips the tunnel. It compares the code with the state only, so it does not notice changes made outside Terraform. CI plans this way.

The provider signs in as the `TI Ameciclo` group using a short-lived AAD token, not a stored password.

## Repository layout

```
groundwork/
├── docs/connecting.md              # Tested VM/DB connection guide
├── docs/postgres-migration.md      # Runbook: move to the public Postgres server
├── docs/terraform-migration.md     # Runbook: move the state from Pulumi to Terraform
├── .github/workflows/              # CI (terraform plan on PRs)
└── infrastructure/terraform/       # Azure VNet, VM, Postgres, Storage (one file per area)
```

## Prerequisites

- [Terraform](https://developer.hashicorp.com/terraform/install) 1.11+ (`mise install` gets the pinned version)
- [Azure CLI](https://docs.microsoft.com/en-us/cli/azure/install-azure-cli) (logged in)
- SSH key pair
- Membership in the `TI Ameciclo` Entra ID group (for `az storage`/`az ssh`/AAD-based DB access — see [Access](#access))

The state is self-managed: it lives in `terraform/prod.tfstate`, in the `pulumi-state` container of the `ameciclostorprod` Azure Storage account (the container kept its name from when the project used Pulumi). It contains secrets in plain text, so access to that container is what protects them (see [Security](#security)).

## Initial setup

```bash
az login
cd infrastructure/terraform
terraform init
terraform plan -refresh=false
```

`scripts/setup.sh` does the same with a few access checks.

After a new VM is created, it takes ~5–10 minutes to finish cloud-init and bring up Coolify. SSH in to check progress:

```bash
ssh azureuser@$(terraform output -raw coolify_public_ip)
cloud-init status
sudo docker ps
```

Once Coolify is running, set its public domain via the UI (initial access via SSH tunnel: `ssh -L 8000:localhost:8000 -L 6001:localhost:6001 -L 6002:localhost:6002 azureuser@<vm-ip>`), then everything afterwards is via `https://coolify.az.ameciclo.org`.

### Configuration

Production values are in `infrastructure/terraform/terraform.tfvars`; every variable is described in `variables.tf`. `project_name`, `location` and `environment` are part of resource names or placement: changing them would recreate production (`prevent_destroy` blocks that).

### Outputs

```bash
terraform output                          # all of them (secrets hidden)
terraform output -raw coolify_public_ip
```

| Output | Description |
|---|---|
| `coolify_public_ip` / `coolify_ssh_command` | VM public IP / ready-to-use SSH command |
| `postgresql_pub_server_fqdn` | Database server FQDN |
| `strapi_pub_db_password` / `atlas_pub_db_password` / `ameciclo_pub_db_password` | App role passwords (`terraform output -raw <name>` to reveal) |
| `ameciclops_client_secret` | Client secret of the Ameciclops agent |
| `resource_group_name` | Azure resource group |
| `storage_account_name` | Blob storage account |

## DNS

DNS is hosted at Cloudflare. Records currently in use:

| Hostname | Type | Target | Cloudflare proxy |
|---|---|---|---|
| `coolify.az.ameciclo.org` | A | VM public IP | DNS-only (grey) |
| `strapi.az.ameciclo.org` | A | VM public IP | DNS-only (grey) |

Coolify-provided Traefik issues Let's Encrypt certs via HTTP-01 challenge, which requires direct (DNS-only) access. Cloudflare proxy can be enabled later if you want CDN/WAF in front, but Let's Encrypt renewal needs to be reconfigured for DNS-01 first.

## Adding new apps in Coolify

1. In Coolify UI: **+ Add Resource** → **Docker Image** (or **Public/Private Repository** for git-based)
2. Configure ports, domain, env vars
3. For automated deploys on git push: get the deploy webhook URL from the resource's **Webhooks** tab and add a `curl` step to the app's CI workflow

## Cost estimate

| Service | Tier | Monthly |
|---|---|---|
| PostgreSQL | Standard_B2s | ~$24 |
| VM | Standard_B4as_v2 | ~$70 |
| Storage | Standard LRS | ~$2 |
| Networking | Standard | ~$8 |
| **Total** | | **~$104** |

(Estimates for West US 3, in USD. Actuals will vary.)

## Security

- PostgreSQL is private (VNet-only)
- SSH accepts a shared keypair (`admin_ssh_public_key`) *and* Azure AD login (see [Access](#access)) — the NSG still allows SSH from any source IP, so treat this as a known gap, not a solved one
- NSG opens only 22 / 80 / 443
- Infrastructure secrets (DB passwords, the Ameciclops client secret) are in the Terraform state in **plain text**. The protection is Entra ID: only members of `TI Ameciclo` and the CI identity can read the `pulumi-state` blob container, so state secrets are exactly as exposed as that access. Keep that container's RBAC limited to them. Application secrets live in Coolify per-app env vars
- HTTPS is automatic for any domain configured on a Coolify resource

## Access

Members of the **TI Ameciclo** Entra ID group can access the VM and database using their own Azure AD identity — no shared SSH key or DB password needed, and access can be revoked per-person by removing them from the group.

See **[docs/connecting.md](docs/connecting.md)** for tested, step-by-step commands (SSH, tunneling to the private-only Postgres server, and the non-obvious AAD username quirk for group-based DB admin).

## CI

PRs touching `infrastructure/terraform/**` automatically run `terraform plan -refresh=false` ([`.github/workflows/terraform-plan.yml`](.github/workflows/terraform-plan.yml)) and comment the result. It compares the code with the state, not with Azure. It authenticates to Azure via OIDC (no stored client secret) — a federated Entra ID app scoped to this repo's PRs, with `Reader` on the resource group and `Storage Blob Data Contributor` on the `pulumi-state` container only. Runs only for PRs from within the org: GitHub withholds the OIDC token and secrets from fork-originated PRs by default, so this fails closed rather than exposing Azure access to outside contributors.

## Common operations

```bash
# Infrastructure
cd infrastructure/terraform
terraform output                              # All outputs
terraform plan                                # Compare code, state and Azure (needs the tunnel)
terraform apply                               # Apply changes

# VM
ssh azureuser@$(terraform output -raw coolify_public_ip)
sudo docker ps                                # Running containers
sudo journalctl -u docker --since '1 hour ago' # Docker daemon logs
```

## Replacing the VM

Application data lives outside the VM, so it can be replaced (OS upgrade, fresh install, etc.). Editing `cloud-init.yaml` alone does nothing to the existing VM: Terraform ignores it and the SSH key after creation. To replace it on purpose:

1. Remove `prevent_destroy` from `azurerm_linux_virtual_machine.coolify` in `vm.tf`, and give `os_disk` a new name (the old disk is kept and would collide).
2. Run `terraform apply -replace=azurerm_linux_virtual_machine.coolify` and read the plan. The NIC and public IP must not be in it, so DNS doesn't change.
3. Put `prevent_destroy` back.

The previous VM's data (Coolify database, application configs) is *not* preserved. Re-run Coolify's onboarding and re-add applications. Application data (Postgres, Blob) is unaffected.

---

**Built by Ameciclo** | [ameciclo.org](https://ameciclo.org) | [GitHub](https://github.com/Ameciclo)
