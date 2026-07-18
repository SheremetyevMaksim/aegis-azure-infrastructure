---
title: ADR-0008 — Storage tier в East Asia
status: Accepted
date: 2026-07-18
related:
  - docs/adr/0003-multi-region-topology.md
  - docs/topology.md
  - terraform/azure.tf
  - terraform/storage.auto.tfvars
---

# ADR-0008: Storage tier в East Asia

## Status

Accepted (2026-07-18). Supersedes только выбор региона r3 из ADR-0003.

## Context

В `southeastasia` все подходящие 2-vCPU SKU получили subscription-level
`NotAvailableForSubscription`, хотя regional/family quota оставалась свободной.
Read-only проверка Azure Resource SKUs, quota и Retail Prices показала, что
`eastasia` поддерживает `Standard_D2as_v5`: 2 vCPU, 8 GiB, Gen2, Premium IO,
четыре data disks и PAYG не выше исходного D2s_v5.

Существующая Packer image version защищена от изменения и реплицирована только
в Australia East, Australia Southeast и Southeast Asia. Azure разрешает создавать
VM из Gallery image version только в replication regions.

## Decision

- r3/storage переносится в `eastasia` без изменения адресного пространства
  `10.12.0.0/16` и WireGuard identity.
- Только `az-storage` использует Canonical Ubuntu 22.04 LTS Gen2 marketplace
  image и conditional Ansible bootstrap пакетов.
- `az-app`, `az-db`, `az-kafka`, `az-etcd` продолжают использовать защищённую
  Packer image version.
- Location и size задаются отдельными variables
  `azure_storage_location`/`azure_storage_vm_size`.
- Replacement разрешён только для пустого r3 scope и peerings к r3; backend,
  gallery/image и четыре существующие VM исключены.

## Consequences

- Storage tier остаётся отдельным APAC fault domain и проходит full-mesh Verify.
- Immutable-base исключение локализовано одним host variable; bootstrap делает
  marketplace path воспроизводимым.
- Gallery replication set и image version остаются неизменными.
- Post-migration Terraform plan обязан быть `No changes`.
