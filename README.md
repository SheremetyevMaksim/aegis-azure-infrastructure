# Aegis Azure Infrastructure

A team-built educational DevOps capstone that deploys and verifies a production-style, multi-region platform in Microsoft Azure using Terraform, Packer, Ansible, PowerShell and Docker Compose.

> **Verified demonstration state:** 18 July 2026. Five virtual machines were deployed across three Azure regions; Terraform finished with a clean post-deployment plan; Ansible completed with `failed=0` and `unreachable=0`; verification confirmed WireGuard connectivity, storage, observability, application services and the restricted Nginx health surface.

## What this project demonstrates

- multi-region Azure infrastructure managed as code;
- remote Terraform state authenticated through Microsoft Entra ID;
- immutable-image workflow with Packer and Azure Compute Gallery;
- generated Ansible inventory and bastion-based SSH access;
- WireGuard full mesh over Azure VNet peering;
- role-based host configuration, storage and service deployment;
- Kafka KRaft, native database services and PostgreSQL replication playbooks;
- a five-service FastAPI demonstration application;
- VictoriaMetrics, Grafana and Node Exporter observability;
- a guarded PowerShell orchestrator with saved plans, explicit confirmations, checkpoints, resume and verification;
- non-destructive CI and full-history secret scanning.

This is a **demonstration platform**, not a claim of production readiness. High availability, TLS, external secret management, offsite backup and tested disaster recovery remain explicit gaps.

## Current architecture

```mermaid
flowchart TB
  Internet((Internet)) -->|SSH allowlist and HTTP health| APP

  subgraph R1["r1 — australiaeast"]
    APP["az-app\nNginx, Compose services,\nGrafana, VictoriaMetrics"]
    DB["az-db\nPostgreSQL, MongoDB, Redis"]
  end

  subgraph R2["r2 — australiasoutheast"]
    KAFKA["az-kafka\nKafka KRaft"]
    ETCD["az-etcd\netcd"]
  end

  subgraph R3["r3 — eastasia"]
    STORAGE["az-storage\nRAID5 backup target"]
  end

  APP <-. WireGuard .-> DB
  APP <-. WireGuard .-> KAFKA
  APP <-. WireGuard .-> ETCD
  APP <-. WireGuard .-> STORAGE
  DB <-. WireGuard .-> KAFKA
  DB <-. WireGuard .-> ETCD
  DB <-. WireGuard .-> STORAGE
  KAFKA <-. WireGuard .-> ETCD
  KAFKA <-. WireGuard .-> STORAGE
  ETCD <-. WireGuard .-> STORAGE
```

Only `az-app` has a public IP. Administrative access to private nodes uses SSH `ProxyJump`; service traffic uses the `10.100.0.0/24` WireGuard overlay.

The current application profile is intentionally hybrid:

- `ledger-api`, `normalizer` and `matcher` use stateful containers on `az-app`;
- `producer` and `tx-writer` use the remote Kafka node over WireGuard;
- native PostgreSQL/MongoDB/Redis remain available on `az-db` for the target topology;
- PostgreSQL replication and cutover playbooks are included, but production failover evidence is not claimed.

See [ARCHITECTURE.md](ARCHITECTURE.md), [network topology](docs/topology.md) and [known limitations](docs/KNOWN_LIMITATIONS.md).

## Delivery flow

```text
Packer image prerequisite
        ↓
Terraform saved plan and safety gate
        ↓
Azure apply
        ↓
Generated SSH config and Ansible inventory
        ↓
SSH readiness
        ↓
Ansible foundation and services
        ↓
Application deployment
        ↓
Read-only verification
        ↓
Post-deployment Terraform no-change check
```

The main operator interface is `scripts/aegis.ps1`:

```powershell
# Non-destructive checks and saved plan
.\scripts\aegis.ps1 -Action Plan

# Staged deployment with explicit confirmation
.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment

# Read-only acceptance checks
.\scripts\aegis.ps1 -Action Verify

# Current deployment state
.\scripts\aegis.ps1 -Action Status

# Separate destructive workflow with its own confirmation
.\scripts\aegis.ps1 -Action Destroy -ConfirmDestroy
```

Deployment safety controls include:

- explicit typed confirmation;
- saved Terraform plans;
- blocking unexpected delete/replace actions;
- dirty-tree and prerequisite checks;
- stage checkpoints and resume;
- redacted logs;
- separate deployment and destroy entry points.

Detailed procedures are in the [Deployment Guide](docs/DEPLOYMENT_GUIDE.md), [Demo Runbook](docs/DEMO_RUNBOOK.md) and [Rollback and Destroy guide](docs/ROLLBACK_AND_DESTROY.md).

## Verification evidence

The verified demo run recorded:

- five canonical nodes in generated inventory;
- five VMs across `australiaeast`, `australiasoutheast` and `eastasia`;
- successful SSH readiness for every node;
- successful `site.yml` and `deploy.yml` execution;
- WireGuard full-mesh connectivity;
- Node Exporter and observability services;
- RAID5 creation and mount on the storage node;
- ten Docker Compose services;
- Nginx exposing only allowlisted health/readiness routes;
- application ports bound to loopback;
- runtime credentials generated outside Git;
- a final Terraform plan with no changes.

The detailed evidence and remaining blockers are maintained in [Deployment Readiness](docs/DEPLOYMENT_READINESS.md).

## Repository validation

GitHub Actions run non-destructive checks only. CI does not receive Azure credentials and does not execute `apply`, `destroy`, Packer builds or remote Ansible.

Local repository checks:

```powershell
python scripts/validate_repository.py

git diff --check
```

The validation workflow covers repository structure, YAML/JSON/Python syntax, local Markdown links, Docker Compose configuration, Terraform format/init-without-backend/validate, Packer format/syntax, Ansible syntax and PowerShell parsing. A separate security workflow scans Git history with Gitleaks.

## Technology stack

| Area | Technologies |
|---|---|
| Cloud and IaC | Microsoft Azure, Terraform, Azure Blob backend, Microsoft Entra ID |
| Image lifecycle | Packer, Azure Compute Gallery |
| Configuration | Ansible, Jinja2, generated inventory |
| Network | Azure VNet peering, NSG, UFW, WireGuard, SSH ProxyJump |
| Runtime | Linux, Docker Compose, Nginx, FastAPI |
| Stateful services | PostgreSQL, MongoDB, Redis, Kafka KRaft, etcd, RAID5/LVM |
| Observability | VictoriaMetrics, Grafana, Node Exporter, Prometheus metrics |
| Orchestration | PowerShell 7, WSL2 integration |
| Quality and security | GitHub Actions, Gitleaks, repository validator |

## Repository map

```text
.github/       non-destructive CI, security scanning and PR template
ansible/       host, network, storage, service and application automation
app/           five FastAPI demonstration services
terraform/     Azure resources, backend configuration and generated inventory
packer/        immutable Ubuntu image definition
scripts/       guarded PowerShell orchestration and repository validation
docs/          runbooks, ADRs, readiness evidence and interview walkthrough
db-config/     database configuration artifacts
provision/     legacy/bootstrap helpers retained for documented scenarios
```

## Collaboration and personal contribution

Aegis was developed collaboratively as an educational capstone. Publication was agreed with the project owner and team members. Original Git authorship is preserved.

My public-release contribution includes deployment readiness analysis, the guarded PowerShell deployment workflow, verification and operational documentation, security review, repository hardening and portfolio presentation.

See [CONTRIBUTORS.md](CONTRIBUTORS.md) for attribution. Git history remains the authoritative record for individual changes.

## Documentation for review and interviews

- [Project Guide](docs/PROJECT_GUIDE.md)
- [Architecture](ARCHITECTURE.md)
- [Interview Guide](docs/INTERVIEW_GUIDE.md)
- [Project Walkthrough](docs/PROJECT_WALKTHROUGH.md)
- [Presentation scenarios](docs/PRESENTATION.md)
- [Deployment Readiness](docs/DEPLOYMENT_READINESS.md)
- [Known Limitations](docs/KNOWN_LIMITATIONS.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [ADR index](docs/adr/README.md)
