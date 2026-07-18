---
title: Руководство по демонстрационной раскатке
status: stable
audience: [ops, llm, reviewers]
last_verified: 2026-07-18
related:
  - docs/adr/0008-storage-tier-eastasia.md
  - docs/DEMO_RUNBOOK.md
  - docs/ROLLBACK_AND_DESTROY.md
---

# Deployment Guide

Канонический entrypoint:

`.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment`

Скрипт требует typed confirmation `DEPLOY AEGIS`, read-only проверяет Backend и
pinned Image, затем выполняет Terraform saved plan → SSH readiness → Ansible →
Application → Verify. Он не создаёт backend/gallery, не запускает Packer build и
не делает автоматический import. Resume использует checkpoints в
`.aegis/checkpoints`, привязанные к hash source/backend/tfvars; Terraform даже
при Resume всегда строит и проверяет новый saved plan. Destroy имеет отдельный
gate и не является частью Deploy.

Обязательные локальные prerequisites: PowerShell, Azure CLI, Terraform, Packer,
WSL2/Ansible, активная Azure CLI session, Entra-only `terraform/backend.hcl`,
локальные tfvars, SSH key и WSL runtime-secret file mode 0600. Значения secrets
никогда не выводятся и не хранятся в Git.

Storage tier задаётся отдельными параметрами в `terraform/storage.auto.tfvars`:
`azure_storage_location` и `azure_storage_vm_size`. Текущий r3 — `eastasia` /
`Standard_D2as_v5`; остальные четыре VM продолжают использовать общий size и
защищённую Packer image. Storage marketplace fallback и причины решения описаны
в ADR-0008. Версия Gallery для четырёх существующих VM отдельно закреплена через
`azure_gallery_image_version`, чтобы появление новой версии не вызвало replacement.

Перенос пустого r3 был одноразовым согласованным исключением и выполнен только по
отдельно сохранённому и просмотренному plan. После миграции обычный оркестратор
блокирует любой delete/replacement; любое последующее исключение требует нового
явного gate и отдельного review. Изменение четырёх существующих VM, backend,
gallery или image version всегда блокирует deployment.

Read-only повторная проверка:

`.\scripts\aegis.ps1 -Action Verify`

Она проверяет WireGuard full mesh, Node Exporter, storage RAID5/mount,
Docker/Grafana/VictoriaMetrics, десять Compose services, health/readiness и HTTP
ingress без вывода ключей, credentials или payloads. Проверенный публичный
application endpoint: `http://<app-public-ip>/ledger/health`; прямые порты
Compose `8081–8085` доступны только на loopback app VM.
