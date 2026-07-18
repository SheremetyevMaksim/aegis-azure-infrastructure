# Rollback and Destroy

Rollback is not Destroy. Roll back Git/config/image release first; restore data
from backup as a separate PostgreSQL procedure. Keep the previous primary during
cutover acceptance and verify smoke tests before cleanup.

Destroy is intentionally not implemented by the current orchestrator. The
`Destroy` action requires typed `DESTROY AEGIS` plus `ConfirmDestroy`; PlanOnly
only records a no-mutation preview, and every non-preview invocation stops
without deleting resources.

Any future destroy implementation must be reviewed separately and add a saved
plan, an exact allowlist, and default protection for the backend, backups and
evidence. Its intended cleanup order is application, Ansible-managed services,
Terraform compute/network, then only explicitly approved resource groups.

Before cleanup preserve redacted summary/logs, plan, image version, backup/restore
evidence, checkpoint state and the final configuration manifest.
