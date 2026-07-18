# Quick Reference

Nodes: `az-app` 10.100.0.10, `az-db` 10.100.0.11, `az-kafka` 10.100.0.12,
`az-etcd` 10.100.0.13, `az-storage` 10.100.0.14. These are overlay labels,
not Azure identifiers.

Pipeline: Preflight → read-only Backend/Image checks → saved Terraform plan/apply
→ Ansible → Application → Verify.

```powershell
.\scripts\aegis.ps1 -Action Preflight
.\scripts\aegis.ps1 -Action Plan
.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment
.\scripts\aegis.ps1 -Action Verify
.\scripts\aegis.ps1 -Action Status
```

Success means clean checks, expected stages, healthy endpoints, mesh/RAID
evidence and redacted summary. Stop on missing prerequisites, secret leakage,
unexpected change/replacement/delete, quota failure or loss of approval.
