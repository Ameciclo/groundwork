#!/usr/bin/env python3
"""Fail unless a `terraform show -json` plan (stdin) changes no infrastructure."""
import json
import sys

plan = json.load(sys.stdin)
bad, imports = [], 0
for rc in plan.get("resource_changes", []):
    actions = rc["change"]["actions"]
    imports += "importing" in rc["change"]
    if actions not in (["no-op"], ["read"]):
        before, after = rc["change"]["before"] or {}, rc["change"]["after"] or {}
        unknown = rc["change"].get("after_unknown") or {}
        # Attribute names only: values may be secret
        keys = sorted(k for k in set(before) | set(after) | set(unknown)
                      if before.get(k) != after.get(k) or unknown.get(k))
        bad.append(f"  {'/'.join(actions)}: {rc['address']} {keys}"
                   + (f" REPLACED BECAUSE OF {rc['change']['replace_paths']}"
                      if rc["change"].get("replace_paths") else ""))
print(f"plan: {imports} to import, {len(bad)} to create/update/replace/destroy")
if bad:
    print("\n".join(bad))
    sys.exit(1)
