# Contributing

## Workflow

1. Создайте отдельную ветку от актуального `main`.
2. Не коммитьте generated/runtime artifacts и secrets.
3. Сделайте изменение минимального scope.
4. Обновите ADR/SSOT, если меняются архитектура, topology, ports или storage layout.
5. Выполните локальные проверки.
6. Откройте Pull Request с описанием причины, риска, validation и rollback.

Прямые изменения `main` не рекомендуются.

## Local checks

```powershell
python .\scripts\validate_repository.py
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false -input=false
terraform -chdir=terraform validate
packer fmt -check .\packer\ubuntu-base.pkr.hcl
$env:POSTGRES_PASSWORD = "ci-placeholder"
docker compose config --quiet
```

Для Ansible используйте отдельный CI/test inventory; не запускайте remote playbooks без approved deployment gate.

## Commit style

Рекомендуемый формат:

```text
feat(scope): add capability
fix(scope): correct behavior
docs(scope): update documentation
ci(scope): add validation
security(scope): harden secret handling
chore(scope): maintenance
```

## Documentation

- Основной язык — русский, технические термины сохраняются на английском.
- Нетривиальные решения фиксируются ADR.
- Mermaid используется вместо вручную нарисованных архитектурных PNG.
- Current state и target state должны быть разделены.
- Не заявляйте runtime evidence без фактической проверки.

## Generated files

Не редактируйте вручную:

- `terraform/.generated/`;
- `ansible/inventory/hosts.ini` и `ansible/inventory/host_vars/*.yml`, если изменение не внесено одновременно в `terraform/inventory.tf`;
- `.terraform/`, `*.tfstate*`, saved plans;
- `.aegis/` checkpoints/logs/reports.

## Cloud safety

CI и обычный documentation PR не должны выполнять cloud mutations. Любой deployment требует reviewed plan, отдельного approval и safety gates `scripts/aegis.ps1`.
