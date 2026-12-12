#!/bin/bash
set -euo pipefail

# One-off: move the state of the `prod` stack from Pulumi to Terraform.
#
#   ./migrate-state.sh          # dry run: build the state locally and verify it
#   ./migrate-state.sh --push   # same, then upload it as the Terraform state
#
# It never changes infrastructure: it aborts unless the plan is imports only.
# The Pulumi state is only read. Needs `az login`, the Postgres tunnel on port
# 15433 (see docs/connecting.md), and pulumi, terraform and python3.

PUSH=false
[ "${1:-}" = "--push" ] && PUSH=true

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$HERE")
STACK=organization/ameciclo-infrastructure/prod

# Everything here holds secrets in plain text: private directory, always removed
umask 077
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

export PULUMI_CONFIG_PASSPHRASE=""
export PULUMI_BACKEND_URL="azblob://pulumi-state?storage_account=ameciclostorprod"
export TF_IN_AUTOMATION=1 TF_INPUT=0
if [ -z "${PGPASSWORD:-}" ]; then
    PGPASSWORD=$(az account get-access-token --resource-type oss-rdbms --query accessToken -o tsv)
    export PGPASSWORD
fi

# Reads the blob directly: just initialising the azurerm backend writes an empty
# state file, and the dry run must not write anything remote.
echo "== Checking that there is no Terraform state yet"
BLOB=(--account-name ameciclostorprod --container-name pulumi-state --name terraform/prod.tfstate --auth-mode login)
if [ "$(az storage blob exists "${BLOB[@]}" --query exists -o tsv)" = "true" ]; then
    az storage blob download "${BLOB[@]}" --file "$WORK/remote.tfstate" --no-progress > /dev/null
    COUNT=$(python3 -c 'import json, sys; print(len(json.load(open(sys.argv[1]))["resources"]))' "$WORK/remote.tfstate")
    if [ "$COUNT" -ne 0 ]; then
        echo "Error: the remote Terraform state already has resources. Nothing to migrate."
        exit 1
    fi
fi

echo "== Reading the Pulumi state"
pulumi stack export --stack "$STACK" --show-secrets --file "$WORK/pulumi.json" > /dev/null

# A copy of the configuration with a local backend, so nothing below can touch
# the remote state
TF="$WORK/tf"
mkdir "$TF"
cp "$ROOT"/*.tf "$ROOT"/*.tfvars "$ROOT"/cloud-init.yaml "$ROOT"/.terraform.lock.hcl "$TF/"
python3 "$HERE/pulumi_to_tf.py" "$WORK/pulumi.json" "$TF"
mv "$TF/seed.tfstate" "$TF/terraform.tfstate"
printf 'terraform {\n  backend "local" {}\n}\n' > "$TF/backend_override.tf"
terraform -chdir="$TF" init -input=false > /dev/null

check() {
    terraform -chdir="$TF" show -json "$1" | python3 "$HERE/check_plan.py"
}

echo "== Planning (refreshes every resource; takes a few minutes)"
terraform -chdir="$TF" plan -out=import.tfplan > "$WORK/plan.log" || { tail -50 "$WORK/plan.log"; exit 1; }
check import.tfplan

echo "== Importing into the local state"
terraform -chdir="$TF" apply import.tfplan > /dev/null

echo "== Planning again: must be empty"
terraform -chdir="$TF" plan -out=verify.tfplan > /dev/null
check verify.tfplan
echo "   $(terraform -chdir="$TF" state list | grep -vc '^data\.') resources in the Terraform state"

if ! $PUSH; then
    echo "OK: dry run. Re-run with --push to upload the state."
    exit 0
fi

echo "== Uploading the state"
terraform -chdir="$ROOT" init -input=false > /dev/null
terraform -chdir="$ROOT" state push "$TF/terraform.tfstate"
terraform -chdir="$ROOT" plan -input=false -out="$WORK/remote.tfplan" > /dev/null
terraform -chdir="$ROOT" show -json "$WORK/remote.tfplan" | python3 "$HERE/check_plan.py"
echo "Done. Terraform now manages the infrastructure: do not run \`pulumi up\` again."
