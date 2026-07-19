---
title: Known Limitations and Production Gap
status: stable
audience: [reviewers, contributors, ops]
last_verified: 2026-07-19
related:
  - ../README.md
  - ../ARCHITECTURE.md
  - DEPLOYMENT_READINESS.md
---

# Known Limitations and Production Gap

Документ отделяет подтверждённый demonstration scope от production requirements.

## P0 — перед реальной эксплуатацией

| Area | Current limitation | Required direction |
|---|---|---|
| High Availability | Single ingress, Kafka broker и etcd node | Redundant ingress, multi-broker Kafka, 3/5-member etcd or remove it |
| TLS and identity | Public demo HTTP и PLAINTEXT application protocols inside WireGuard | TLS termination, service identity, mTLS where justified |
| Secrets | Vault ciphertext и local runtime injection | Azure Key Vault/SOPS/external secrets, rotation procedure |
| Backup/restore | RAID5 target без full restore rehearsal | Offsite immutable backups, retention, scheduled restore tests |
| PostgreSQL | Replication/cutover automation без production failover rehearsal | RPO/RTO criteria, fencing, promotion/rejoin procedure, tested rollback |
| State placement | Hybrid Compose/native stateful model | Explicit migration and decommission plan |
| SSH trust | `UserKnownHostsFile=/dev/null` in generated config | Persisted known_hosts/host CA or another managed trust model |
| Supply chain | Some remote downloads lack checksum/signature verification | Pin versions and verify signatures/checksums |

## P1 — engineering quality

- Application unit/integration tests are insufficient.
- Normalizer error semantics can report `accepted` after downstream failure.
- Database schema bootstrap is embedded in service startup instead of a migration tool.
- Dependency update policy and container vulnerability scanning require expansion.
- Terraform contains environment-specific names and is not yet a reusable module.
- Unused provider declarations and legacy provisioning scripts should be removed after state-safe review.
- Ansible roles contain shell/command tasks that need stricter `changed_when`, checksum and idempotency review.
- Docker Compose includes a local ZooKeeper-based Kafka for one flow while the remote tier uses KRaft; this is intentional for the current demo but increases cognitive load.

## P2 — platform evolution

- Kubernetes migration for stateless/ingress workloads;
- centralized logs and traces;
- SLO/error-budget dashboards and actionable alerting;
- policy as code and cloud security posture checks;
- cost budgets, expiry tags and automated cleanup workflow;
- environment promotion and signed release artifacts.

## What is already verified

The limitations above do not invalidate the completed demo evidence: five-node deployment, WireGuard mesh, storage mount, observability, Compose services, Nginx health path, clean post-deploy Terraform plan and external runtime secret handling were verified on 18 July 2026.
