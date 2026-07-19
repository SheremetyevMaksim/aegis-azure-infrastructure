---
title: Aegis Architecture
status: stable
audience: [contributors, reviewers, ops]
last_verified: 2026-07-19
related:
  - README.md
  - docs/topology.md
  - docs/ports.md
  - docs/DEPLOYMENT_READINESS.md
  - docs/KNOWN_LIMITATIONS.md
---

# Aegis Architecture

## 1. Architectural intent

Aegis is an educational multi-region Azure platform built to demonstrate a complete infrastructure delivery path rather than a production SLA. The design separates ingress, stateful, messaging, coordination and storage responsibilities across five Linux virtual machines.

The repository distinguishes three views:

1. **Current infrastructure** — deployed and verified Azure, network, hosts, storage, observability and application runtime.
2. **Current application path** — a hybrid demonstration profile using both local Compose dependencies and remote Kafka.
3. **Target architecture** — the intended fully remote service topology and production hardening direction.

Claims about target state must not be presented as completed evidence.

## 2. Current infrastructure topology

| Tier | Node | Azure region | Public IP | Current responsibility |
|---|---|---|---|---|
| Ingress/application | `az-app` | `australiaeast` | Yes | Nginx, five FastAPI services, local Compose dependencies, Grafana, VictoriaMetrics |
| Database | `az-db` | `australiaeast` | No | Native PostgreSQL, MongoDB and Redis; PostgreSQL replication target/source roles |
| Messaging | `az-kafka` | `australiasoutheast` | No | Kafka in KRaft mode |
| Coordination | `az-etcd` | `australiasoutheast` | No | Single-node etcd demonstration service |
| Storage/DR | `az-storage` | `eastasia` | No | RAID5 storage and backup target |

```mermaid
flowchart TB
  Internet((Internet)) -->|22 allowlisted, 80 health| APP

  subgraph R1["australiaeast"]
    APP["az-app\nNginx + application + observability"]
    DB["az-db\nPostgreSQL + MongoDB + Redis"]
  end

  subgraph R2["australiasoutheast"]
    KAFKA["az-kafka\nKafka KRaft"]
    ETCD["az-etcd\netcd"]
  end

  subgraph R3["eastasia"]
    STORAGE["az-storage\nRAID5"]
  end

  APP <-. WG .-> DB
  APP <-. WG .-> KAFKA
  APP <-. WG .-> ETCD
  APP <-. WG .-> STORAGE
  DB <-. WG .-> KAFKA
  DB <-. WG .-> ETCD
  DB <-. WG .-> STORAGE
  KAFKA <-. WG .-> ETCD
  KAFKA <-. WG .-> STORAGE
  ETCD <-. WG .-> STORAGE
```

The VNet topology is a full mesh across three regions. WireGuard creates an encrypted service overlay with deterministic node addresses in `10.100.0.0/24`.

## 3. Network and access boundaries

- Only `az-app` receives a public IP.
- SSH is restricted to `operator_ip` and private nodes are accessed through `ProxyJump`.
- Nginx exposes demonstration health/readiness routes; direct FastAPI ports are loopback-only.
- Database and messaging ports are not opened to the Internet.
- NSG controls the Azure edge, while UFW and WireGuard enforce host/service boundaries.
- WireGuard protects transport, but it is not a substitute for service identity or application-level TLS.

The authoritative address and port references are [docs/topology.md](docs/topology.md) and [docs/ports.md](docs/ports.md).

## 4. Current application runtime

Five FastAPI services are deployed on `az-app`:

| Service | Port | Current data path |
|---|---:|---|
| `ledger-api` | 8081 | Compose PostgreSQL |
| `normalizer` | 8082 | Compose MongoDB, Redis and Kafka |
| `matcher` | 8083 | Compose Redis |
| `producer` | 8084 | Remote Kafka on `az-kafka` through WireGuard |
| `tx-writer` | 8085 | Remote Kafka to Compose PostgreSQL |

```mermaid
flowchart LR
  Client --> Nginx
  Nginx --> Ledger[ledger-api]
  Ledger --> LPG[(Compose PostgreSQL)]
  Normalizer --> LM[(Compose MongoDB)]
  Normalizer --> LR[(Compose Redis)]
  Normalizer --> LK[(Compose Kafka)]
  Matcher --> LR
  Producer --> RK[(Remote Kafka KRaft)]
  RK --> Writer[tx-writer]
  Writer --> LPG
```

This hybrid profile is intentional for the current demonstration. Native services on `az-db` and the replication/cutover automation represent the migration and resilience workstream, not proof that every application dependency already uses the remote tier.

## 5. Infrastructure delivery plane

```mermaid
flowchart LR
  Packer --> Gallery[Azure Compute Gallery]
  Terraform --> Azure[Azure resource graph]
  Terraform --> Generated[SSH config and Ansible inventory]
  Generated --> Ansible
  Ansible --> Hosts[OS, storage, network and services]
  PowerShell --> Packer
  PowerShell --> Terraform
  PowerShell --> Ansible
  PowerShell --> Verify[Read-only verification]
```

Responsibilities:

- **Packer** defines the immutable Ubuntu base image.
- **Terraform** owns Azure resources and generated connection artifacts.
- **Ansible** configures operating systems, disks, WireGuard, stateful services, observability and application deployment.
- **PowerShell** coordinates stages, safety gates, checkpoints and verification.
- **GitHub Actions** performs static/non-destructive validation only.

## 6. Stateful and resilience mechanisms

Implemented mechanisms include:

- dedicated managed disks and LVM/filesystem configuration;
- RAID5 on `az-storage`;
- PostgreSQL streaming-replication setup and verification playbooks;
- planned promotion, post-promotion checks and application repointing;
- Kafka KRaft deployment;
- deployment checkpoints and repeatable verification.

Not yet demonstrated as production evidence:

- automated PostgreSQL failover with fencing and rejoin;
- multi-broker Kafka;
- multi-member etcd;
- immutable offsite backups and restore rehearsal;
- measured RPO/RTO under failure.

## 7. Current evidence

The 18 July 2026 deployment verified:

- five Azure VMs in three regions;
- generated inventory and SSH readiness;
- successful Ansible foundation and application deployment;
- WireGuard full mesh;
- Node Exporter and observability services;
- storage RAID/mount;
- ten Compose services;
- restricted Nginx health/readiness surface;
- credentials outside Git and Terraform state;
- post-deployment Terraform `No changes`.

See [docs/DEPLOYMENT_READINESS.md](docs/DEPLOYMENT_READINESS.md) for the evidence matrix.

## 8. Target direction

The target architecture evolves the demonstration toward:

- redundant ingress and stateless workloads on Kubernetes;
- remote stateful dependencies for all application services;
- service TLS/mTLS and managed identity;
- Azure Key Vault or another external secret-management workflow;
- multi-node Kafka and etcd or removal of unnecessary coordination components;
- offsite immutable backup, restore testing and DR exercises;
- SLOs, alerts, centralized logging and tracing;
- policy as code, cost controls and environment promotion.

The authoritative production-gap list is [docs/KNOWN_LIMITATIONS.md](docs/KNOWN_LIMITATIONS.md).

## 9. Architectural decisions

Key ADRs:

| ADR | Decision |
|---|---|
| [0001](docs/adr/0001-databases-on-vm-not-k8s.md) | Databases remain on VMs for the capstone |
| [0002](docs/adr/0002-disk-isolation-per-database.md) | Database I/O isolation with dedicated disks/LVM |
| [0003](docs/adr/0003-multi-region-topology.md) | Three-region node placement |
| [0004](docs/adr/0004-wireguard-mesh-zero-trust.md) | WireGuard full mesh over VNet peering |
| [0005](docs/adr/0005-remove-generate-tf-py.md) | Terraform files are the infrastructure source of truth |
| [0006](docs/adr/0006-r2-r3-peering.md) | Direct r2-to-r3 peering |
| [0007](docs/adr/0007-local-stateful-in-compose.md) | Explicit hybrid Compose/native stateful profile |
| [0008](docs/adr/0008-storage-tier-eastasia.md) | Storage tier placement and image strategy in eastasia |
