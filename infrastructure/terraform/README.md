# Terraform configuration

Azure infrastructure for Ameciclo: VNet, VM (Coolify), Postgres Flexible Server, Blob Storage. Self-managed state in Azure Blob.

See the [root README](../../README.md) for setup, deployment, configuration, cost, and security. See [docs/connecting.md](../../docs/connecting.md) for SSH/DB access.

```bash
terraform init
terraform plan -refresh=false   # code vs state; no Postgres tunnel needed
```

- `network.tf`: resource group, VNet, NSG rules, private DNS
- `postgres.tf`: server, firewall, databases, extensions
- `postgres-roles.tf`: app login roles and grants
- `storage.tf`: storage account and containers
- `vm.tf`, `cloud-init.yaml`: the Coolify VM and its AAD SSH access
- `ai.tf`, `agent-identity.tf`: AI model and identity of the Ameciclops agent
- `terraform.tfvars`: production values (no secrets)
- `scripts/setup.sh`: one-time local environment setup
- `migration/`: one-off move of the state from Pulumi ([runbook](../../docs/terraform-migration.md)); delete it once done
