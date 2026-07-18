---
title: Runbook демонстрации Aegis
status: stable
audience: [ops, reviewers]
last_verified: 2026-07-18
related:
  - docs/DEPLOYMENT_GUIDE.md
  - docs/DEPLOYMENT_READINESS.md
---

# Demo Runbook

## За 10 минут
Проверить ветку, `git status`, локальные prerequisites, наличие approved backend,
image coordinates и operator SSH key. Открыть readiness matrix и подготовить
PlanOnly fallback.

## Live sequence
Preflight → `.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment` → показать
пять VM/три региона → объяснить backend, image, Terraform и WSL2/Ansible →
показать пять VM в australiaeast/australiasoutheast/eastasia и реальный
Verify/Status evidence. На каждом шаге
говорить, что является кодом, а что deployment-only evidence.

Stop conditions: неизвестный scope, missing backend/image, quota/SKU failure,
потеря Azure login, секрет в логе или destructive command. При quota/network/
Packer/Terraform failure перейти к заранее записанному PlanOnly и walkthrough.
Destroy не использовать как rollback. Verify запускает `ansible/verify.yml` и
должен завершиться `failed=0`, `unreachable=0`; post-Verify Terraform plan должен
вернуть `No changes`.
