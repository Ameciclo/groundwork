# Migrating the state from Pulumi to Terraform

The infrastructure used to be a Pulumi program. This moves the same resources to Terraform **without changing any of them**: only who keeps the record of them changes. Delete `infrastructure/terraform/migration/` and this page once it is done.

## How it works

[`migration/migrate-state.sh`](../infrastructure/terraform/migration/migrate-state.sh) reads the Pulumi state and builds a Terraform state in a private temporary directory:

- Most resources are imported with the IDs Pulumi recorded.
- Generated passwords, the Ameciclops client secret, and the Postgres roles, grants and extension are copied attribute by attribute. Terraform can't import the client secret at all, and an imported `random_password` would be generated again, changing the app passwords.

It stops if a Pulumi resource has no Terraform counterpart, or if the plan has anything other than imports. After importing, it plans again and requires an empty plan.

## Cutover

Do this with nobody running `pulumi up`. You need the tunnel on port 15433 ([connecting.md](connecting.md)) and the Pulumi CLI.

```bash
cd infrastructure/terraform/migration
./migrate-state.sh          # dry run, writes nothing remote
./migrate-state.sh --push   # same checks, then uploads the Terraform state
```

Then re-run the CI check of the PR (it fails while the state is empty), confirm it reports no changes, and merge. From then on, **never run `pulumi up` or `pulumi destroy`** from an old checkout: Pulumi still has its own record of the same resources.

## Going back

The Pulumi state is not modified: it stays at `.pulumi/` in the `pulumi-state` container. Until someone applies a change with Terraform, going back is reverting the PR and deleting `terraform/prod.tfstate`.

Once Terraform is trusted, keep a copy of the old state somewhere safe and remove it with `pulumi stack rm --force prod`. That only forgets the resources. **Not `pulumi destroy`, which deletes them.**

## Afterwards

- The `ManagedBy` tag still says `pulumi`, so that the migration is a strict no-op. Change it in `locals.tf` in a separate PR.
- The state container has no blob versioning or soft delete, so an overwritten or deleted state can't be recovered. Enabling both on the storage account is recommended.
