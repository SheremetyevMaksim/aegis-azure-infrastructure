---
title: Aegis Project Guide
status: stable
audience: [reviewers, contributors]
last_verified: 2026-07-19
related:
  - ../README.md
  - ../ARCHITECTURE.md
  - DEPLOYMENT_READINESS.md
  - KNOWN_LIMITATIONS.md
---

# Aegis Project Guide

## Назначение

Aegis демонстрирует полный DevOps delivery path: immutable image, Azure infrastructure as code, generated inventory, host configuration, application deployment, runtime verification и безопасное повторное выполнение.

Business domain — приём и нормализация финансовых событий, reconciliation и ledger-style запись.

## Infrastructure topology

Пять VM распределены по трём регионам:

- `az-app` — ingress, Compose services, Grafana, VictoriaMetrics;
- `az-db` — native PostgreSQL/MongoDB/Redis и replication target;
- `az-kafka` — Kafka KRaft;
- `az-etcd` — coordination tier;
- `az-storage` — RAID5 backup target.

Узлы соединяются VNet peering и WireGuard full mesh. Точная current architecture описана в [ARCHITECTURE.md](../ARCHITECTURE.md).

## Delivery ownership

- **Packer** создаёт base image для основных VM;
- **Terraform** управляет Azure resource graph и генерирует inventory/SSH config;
- **Ansible** конфигурирует OS, disks, network, services и application;
- **PowerShell** управляет stages, safety gates, checkpoints и verification;
- **GitHub Actions** выполняет только non-destructive quality/security checks.

## Current и target

Current demo подтверждает infrastructure rollout, WireGuard mesh, storage mount, observability, Compose services и Nginx health path. Application data path остаётся гибридным: часть stateful dependencies локальна на `az-app`, remote Kafka используется отдельными producer/consumer services.

Target direction: HA, TLS, persistent SSH host identity, external secrets, offsite backups, tested restore/failover и полностью согласованный stateful cutover.

Критические ограничения не скрываются: [KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md).
