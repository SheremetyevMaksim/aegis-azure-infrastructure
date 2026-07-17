# Demo Runbook

## За 10 минут
Проверить ветку, `git status`, локальные prerequisites, наличие approved backend,
image coordinates и operator SSH key. Открыть readiness matrix и подготовить
PlanOnly fallback.

## Live sequence
Preflight → `.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment` → показать
пять VM/три региона → объяснить backend, image, Terraform и WSL2/Ansible →
показать Verify/Status evidence. На каждом шаге
говорить, что является кодом, а что deployment-only evidence.

Stop conditions: неизвестный scope, missing backend/image, quota/SKU failure,
потеря Azure login, секрет в логе или destructive command. При quota/network/
Packer/Terraform failure перейти к заранее записанному PlanOnly и walkthrough.
Destroy не использовать как rollback.
