# Security Policy

## Supported scope

Security fixes принимаются для текущей ветки `main`. Исторические учебные ветки и старые deployment artifacts могут не поддерживаться.

## Reporting a vulnerability

Не публикуйте секреты, exploit details или реальные cloud identifiers в GitHub Issue.

Предпочтительный канал:

1. GitHub private vulnerability reporting / Security Advisory, если функция доступна в репозитории.
2. В противном случае — приватный контакт с владельцем через GitHub profile.

В сообщении укажите affected file/component, impact, безопасные шаги воспроизведения и рекомендуемое исправление. Не прикладывайте реальные credentials или Terraform state.

## Secret-handling policy

В Git запрещены:

- plaintext passwords, tokens, API keys и connection strings;
- private SSH/WireGuard keys;
- `.env`, `terraform.tfvars`, `backend.hcl`;
- Terraform state и saved plans с sensitive data;
- расшифрованное содержимое Ansible Vault;
- Azure Tenant/Subscription identifiers в логах и публичной документации.

Разрешены:

- `.env.example` и `*.example` с placeholders;
- Ansible Vault ciphertext;
- non-secret deployment defaults;
- redacted logs и metadata-only audit reports.

Runtime credentials создаются вне репозитория. Terraform backend использует Microsoft Entra ID; storage account keys не применяются.

## If a secret is committed

1. Немедленно отозвать/ротировать credential.
2. Остановить публикацию и deployment.
3. Удалить значение из текущего дерева и всей Git history.
4. Повторно выполнить Gitleaks по всем refs и текущему дереву.
5. Проверить CI artifacts, logs, forks и cached state.
6. Зафиксировать incident без публикации secret value.

Удаление строки из последнего коммита не отменяет необходимость ротации.

## CI security boundaries

GitHub Actions в этом репозитории:

- не получает Azure credentials;
- не выполняет `terraform plan` против remote backend, `apply`, `destroy` или `import`;
- не выполняет `packer build`;
- не запускает Ansible против remote hosts;
- выполняет static validation, syntax checks и secret scanning.

## Known security limitations

Demo scope не является production security baseline. Известные ограничения включают отсутствие service mTLS, single-node components, demo-grade Compose authentication, отключённую persistent SSH host-key verification и отсутствие внешнего secrets manager. См. [docs/KNOWN_LIMITATIONS.md](docs/KNOWN_LIMITATIONS.md).
