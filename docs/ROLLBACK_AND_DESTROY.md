# Rollback and Destroy

Rollback is not Destroy. Roll back Git/config/image release first; restore data
from backup as a separate PostgreSQL procedure. Keep the previous primary during
cutover acceptance and verify smoke tests before cleanup.

Destroy is a separate, explicit operation: PlanOnly preview, exact allowlist,
typed `DESTROY AEGIS`, and `ConfirmDestroy`. Safe cleanup order is application,
Ansible-managed services, Terraform compute/network, then only approved resource
groups. Backend, backups and evidence are protected by default.

Before cleanup preserve redacted summary/logs, plan, image version, backup/restore
evidence, checkpoint state and the final configuration manifest.
