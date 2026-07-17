# Deployment Guide

Deployment пока не выполнялся. После проверки и явного подтверждения единственная команда:

`.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment`

Скрипт интерактивно требует точную строку `DEPLOY AEGIS`.

1. Установить PowerShell, Azure CLI, Terraform, Packer и WSL2/Ansible.
2. Выполнить `az login` и безопасно проверить `az account show --query state`.
3. Одобренным отдельным этапом создать Entra-only backend; заполнить локальный
   `terraform/backend.hcl` из `backend.hcl.example` без access keys.
4. Выполнить Packer validate и только после отдельного gate — image build.
5. Выполнить `terraform init -backend-config=backend.hcl`, затем Plan.
6. Через `scripts/aegis.ps1` пройти WSL2/Ansible stage и application stage.
7. Verify проверяет только объявленные read-only evidence.

Перед запуском: `.\scripts\aegis.ps1 -Action Preflight`. Для безопасного просмотра:
`.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment -WhatIf`.
После подтверждения команда Deploy выполняет Backend → Image → Terraform →
Ansible → Application → Verify с checkpoint/resume.
Destroy имеет отдельный gate и не является частью Deploy.
