#!/usr/bin/env python3
"""Turn a Pulumi state export into what Terraform needs to adopt the same resources.

usage: pulumi_to_tf.py <pulumi-export.json (with --show-secrets)> <output dir>

Writes to the output dir:
  seed.tfstate  resources Terraform cannot import without losing a secret
                (generated passwords, the Entra client secret) or at all. Pulumi's
                random/azuread/postgresql providers wrap the same Terraform
                providers, so their attributes carry over one to one.
  imports.tf    `import` blocks, with the IDs Pulumi recorded, for the rest.

Fails if any Pulumi resource is not accounted for, so nothing is dropped silently.
"""
import json
import os
import re
import sys
import uuid

SECRET_SIG = "4dabf18193072939515e22adb298388d"

# Pulumi resource name -> Terraform address
IMPORT = {
    "ameciclo-rg": "azurerm_resource_group.main",
    "ameciclo-vnet": "azurerm_virtual_network.main",
    "k3s-subnet": "azurerm_subnet.vm",
    "k3s-nsg": "azurerm_network_security_group.vm",
    **{
        f"allow-{r}": f'azurerm_network_security_rule.inbound["allow-{r}"]'
        for r in ("ssh", "https", "http", "staging-postgres", "traccar-osmand")
    },
    "postgresql-dns": "azurerm_private_dns_zone.postgres",
    "postgresql-vnet-link": "azurerm_private_dns_zone_virtual_network_link.postgres",
    "postgresql-pub": "azurerm_postgresql_flexible_server.pub",
    "postgresql-pub-aad-admin": "azurerm_postgresql_flexible_server_active_directory_administrator.ti_ameciclo",
    "postgresql-pub-pe": "azurerm_private_endpoint.postgres",
    "postgresql-pub-extensions": "azurerm_postgresql_flexible_server_configuration.extensions",
    **{
        f"pub-{d}-db": f'azurerm_postgresql_flexible_server_database.pub["{d}"]'
        for d in ("strapi", "atlas", "ameciclo")
    },
    "ameciclo-storage": "azurerm_storage_account.main",
    **{c: f'azurerm_storage_container.main["{c}"]' for c in ("media", "backups", "logs")},
    "k3s-pip": "azurerm_public_ip.vm",
    "k3s-nic": "azurerm_network_interface.vm",
    "k3s-vm": "azurerm_linux_virtual_machine.coolify",
    "k3s-aadssh": "azurerm_virtual_machine_extension.aad_ssh",
    "vm-ssh-role-assignment-id": "random_uuid.vm_ssh_role_assignment",
    "vm-ssh-admin-login": "azurerm_role_assignment.vm_ssh_admin_login",
    "ameciclo-ai": "azurerm_cognitive_account.ai",
    "gpt-5-4-mini": "azurerm_cognitive_deployment.gpt_5_4_mini",
    "ameciclops-app": "azuread_application.ameciclops",
    "ameciclops-sp": "azuread_service_principal.ameciclops",
    "ameciclops-reader-id": "random_uuid.ameciclops_reader",
    "ameciclops-reader": "azurerm_role_assignment.ameciclops_reader",
}

# Pulumi resource name -> (type, name, index key)
SEED = {
    "postgresql-pub-admin-password": ("random_password", "postgres_admin", None),
    "ameciclops-secret": ("azuread_application_password", "ameciclops", None),
    "pub-ameciclo-postgis": ("postgresql_extension", "ameciclo_postgis", None),
}
for app in ("strapi", "atlas", "ameciclo"):
    SEED[f"pub-{app}-db-password"] = ("random_password", "db_role", app)
    SEED[f"pub-{app}-role"] = ("postgresql_role", "app", app)
    SEED[f"pub-{app}-db-grant"] = ("postgresql_grant", "database", app)
    SEED[f"pub-{app}-schema-grant"] = ("postgresql_grant", "schema", app)
    SEED[f"pub-{app}-table-grant"] = ("postgresql_grant", "table", app)

# Part of another resource in Terraform
MERGED = {"postgresql-pub-pe-dns": "private_dns_zone_group of azurerm_private_endpoint.postgres"}

SCHEMA_VERSION = {"random_password": 3, "azuread_application_password": 1}
PROVIDER = {
    "random": "hashicorp/random",
    "azuread": "hashicorp/azuread",
    "postgresql": "cyrilgdn/postgresql",
}


def reveal(value):
    """Unwrap Pulumi's secret envelopes."""
    if isinstance(value, dict):
        if SECRET_SIG in value:
            return json.loads(value["plaintext"])
        return {k: reveal(v) for k, v in value.items()}
    if isinstance(value, list):
        return [reveal(v) for v in value]
    return value


def snake(name):
    return re.sub(r"([A-Z])", lambda m: "_" + m.group(1).lower(), name)


def main(export_path, out_dir):
    with open(export_path) as f:
        deployment = json.load(f)["deployment"]
    if deployment.get("pending_operations"):
        sys.exit("error: the Pulumi state has pending operations; resolve them first")

    imports, seeds, unknown, seen = [], {}, [], set()
    ids = {}
    for res in deployment["resources"]:
        if res["type"].startswith("pulumi:"):
            continue  # the stack itself and provider instances
        name = res["urn"].split("::")[-1]
        seen.add(name)
        ids[name] = res.get("id")
        cloudflare = re.fullmatch(r"postgresql-pub-fw-(cloudflare-\d+)", name)
        if cloudflare:
            address = f'azurerm_postgresql_flexible_server_firewall_rule.pub["{cloudflare[1]}"]'
            imports.append((address, res["id"]))
        elif name in IMPORT:
            imports.append((IMPORT[name], res["id"]))
        elif name in SEED:
            attrs = {
                snake(k): v
                for k, v in reveal(res["outputs"]).items()
                if not k.startswith("__")
            }
            # Write-only arguments must never be stored in state
            attrs.pop("password_wo", None)
            seeds[name] = attrs
        elif name not in MERGED:
            unknown.append(f"{name} ({res['type']})")

    missing = (set(IMPORT) | set(SEED) | set(MERGED)) - seen
    if unknown or missing:
        sys.exit(f"error: not mapped: {unknown}; mapped but not in Pulumi: {sorted(missing)}")

    # A setting of the NIC in Pulumi, a resource of its own in Terraform
    imports.append((
        "azurerm_network_interface_security_group_association.vm",
        f"{ids['k3s-nic']}|{ids['k3s-nsg']}",
    ))

    resources = {}
    for name, attrs in seeds.items():
        rtype, rname, key = SEED[name]
        source = PROVIDER[rtype.split("_")[0]]
        block = resources.setdefault((rtype, rname), {
            "mode": "managed",
            "type": rtype,
            "name": rname,
            "provider": f'provider["registry.terraform.io/{source}"]',
            "instances": [],
        })
        instance = {
            "schema_version": SCHEMA_VERSION.get(rtype, 0),
            "attributes": attrs,
            "sensitive_attributes": [],
        }
        if key:
            instance["index_key"] = key
        block["instances"].append(instance)

    state = {
        "version": 4,
        "terraform_version": "1.11.0",
        "serial": 1,
        "lineage": str(uuid.uuid4()),
        "outputs": {},
        "resources": list(resources.values()),
        "check_results": None,
    }
    with open(os.path.join(out_dir, "seed.tfstate"), "w") as f:
        json.dump(state, f, indent=2)
    with open(os.path.join(out_dir, "imports.tf"), "w") as f:
        for address, rid in imports:
            f.write(f"import {{\n  to = {address}\n  id = {json.dumps(rid)}\n}}\n\n")

    print(f"{len(seen)} Pulumi resources: {len(imports) - 1} to import, "
          f"{len(seeds)} carried over, {len(MERGED)} merged "
          "(+1 import: NIC/NSG association)")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
