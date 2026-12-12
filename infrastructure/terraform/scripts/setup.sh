#!/bin/bash

# Ameciclo Infrastructure Setup Script
# Sets up a local environment to run Terraform against the self-managed
# Azure Blob state backend. See README.md's "Initial setup" and "Access"
# sections for the full picture.

set -e

REQUIRED_GROUP="TI Ameciclo"
EXPECTED_TENANT_DOMAIN="ameciclo.onmicrosoft.com"

echo "🚀 Ameciclo Infrastructure Setup"
echo "================================"

# --- Prerequisites ----------------------------------------------------------

if ! command -v terraform &> /dev/null; then
    echo "❌ Terraform not found. Run 'mise install' at the repo root, or install it:"
    echo "   https://developer.hashicorp.com/terraform/install"
    exit 1
fi

if ! command -v az &> /dev/null; then
    echo "❌ Azure CLI not found. Install it first:"
    echo "   https://docs.microsoft.com/en-us/cli/azure/install-azure-cli"
    exit 1
fi

if [ ! -f "versions.tf" ]; then
    echo "❌ Run this script from infrastructure/terraform/"
    exit 1
fi

echo "✅ Prerequisites installed"

# --- Azure login --------------------------------------------------------

echo ""
echo "🔑 Azure login"
echo "=============="

if ! az account show &> /dev/null; then
    echo "Not logged in to Azure CLI — running 'az login'..."
    az login --only-show-errors > /dev/null
fi

TENANT_DOMAIN=$(az account show --query tenantDefaultDomain -o tsv 2>/dev/null)
if [ "$TENANT_DOMAIN" != "$EXPECTED_TENANT_DOMAIN" ]; then
    echo "⚠️  Logged in to tenant '$TENANT_DOMAIN', expected '$EXPECTED_TENANT_DOMAIN'."
    echo "   Run: az login --tenant $EXPECTED_TENANT_DOMAIN"
fi
echo "✅ Azure CLI logged in as $(az account show --query user.name -o tsv)"

# Best-effort check for TI Ameciclo membership. Not required for Azure-only
# changes (those need Contributor + Storage Blob Data Contributor), but
# is required for `az ssh vm` / AAD Postgres login — see README.md#access.
MY_OBJECT_ID=$(az ad signed-in-user show --query id -o tsv 2>/dev/null || true)
if [ -n "$MY_OBJECT_ID" ]; then
    GROUP_ID=$(az ad group show --group "$REQUIRED_GROUP" --query id -o tsv 2>/dev/null || true)
    if [ -n "$GROUP_ID" ]; then
        IS_MEMBER=$(az ad group member check --group "$GROUP_ID" --member-id "$MY_OBJECT_ID" --query value -o tsv 2>/dev/null || echo "false")
        if [ "$IS_MEMBER" != "true" ]; then
            echo "⚠️  You're not a member of the '$REQUIRED_GROUP' Entra ID group."
            echo "   Ask an admin to add you — needed for 'az ssh vm' and AAD Postgres login."
        fi
    fi
fi

# --- Terraform ----------------------------------------------------------------

echo ""
echo "📦 Initializing providers and state backend..."
terraform init

echo ""
echo "🧪 Verifying access (terraform plan)..."
terraform plan -refresh=false

echo ""
echo "🎉 Setup complete!"
echo ""
echo "Next steps:"
echo "   terraform plan     # see what would change"
echo "   terraform apply    # deploy"
echo "   terraform output   # view outputs (IPs, FQDNs, etc.)"
echo ""
echo "For SSH / Postgres access via Azure AD, see README.md's 'Access' section."
