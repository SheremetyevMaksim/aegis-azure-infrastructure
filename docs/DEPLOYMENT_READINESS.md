---
title: Карта готовности к демонстрационной раскатке
status: stable
audience: [ops, reviewers, llm]
last_verified: 2026-07-18
related:
  - ../CLAUDE.md
  - ../ARCHITECTURE.md
  - PROJECT_WALKTHROUGH.md
  - PROJECT_PLAN.md
  - RULES.md
  - runbooks/deploy.md
  - runbooks/deploy-services.md
---

# Deployment readiness

> Матрица ниже сохранена как Stage 0 baseline. Фактический результат
> демонстрационной раскатки и runtime evidence находятся в разделе
> **Stage 3 deployment results** в конце документа.

## Контекст и шкала статусов

Это статическая карта репозитория перед фразой **«Начинаем демонстрационную
раскатку»**. Azure, Terraform, Packer, Ansible, Docker и тесты в рамках этапа 0
не запускались, поэтому runtime-факты не выдаются за подтверждённые. Ранее
сообщённые оператором сведения о подписке считаются входными предположениями, но
не заменяют безопасный preflight.

- **Ready** — код/документация и безопасная проверка согласованы; runtime proof
  получен или не требуется для этого компонента.
- **Partial** — значимая часть есть, но демонстрационный или production-критерий
  ещё не закрыт.
- **Blocked** — известный дефект или отсутствующая зависимость не позволяет
  честно продолжить этап раскатки.
- **Unknown** — статического evidence недостаточно; сначала нужен разрешённый
  read-only preflight.

## Сводка

| Ready | Partial | Blocked | Unknown |
|---:|---:|---:|---:|
| 0 | 13 | 10 | 2 |

## Матрица

| Компонент | Текущее состояние | Подтверждающий файл | Безопасная проверка | Блокирующая проблема | Необходимое исправление | Критерий готовности | Статус |
|---|---|---|---|---|---|---|---|
| Azure subscription | Terraform принимает subscription через variable/provider, но локальный repo не доказывает активный context, Owner, registrations или отсутствие ресурсов. | [`terraform/variables.tf`](../terraform/variables.tf), [`terraform/azure.tf`](../terraform/azure.tf), [`runbooks/deploy.md`](runbooks/deploy.md) | После разрешения read-only: `az account show` только с query `state/isDefault`; `az provider show`; `az group list` с подсчётом, без IDs. | Нет безопасного snapshot текущего context; факт подписки остаётся Unknown. | Добавить redacted preflight и зафиксировать только безопасные boolean/count results. | Account enabled/default, нужные providers Registered, права достаточны, неожиданных ресурсов нет. | **Unknown** |
| Quotas | Пять VM распределены по трём регионам; размер по умолчанию `Standard_D2s_v5`. Документация требует около 12 vCPU, но quota региональная. | [`terraform/azure.tf`](../terraform/azure.tf), [`terraform/variables.tf`](../terraform/variables.tf), [`runbooks/deploy.md`](runbooks/deploy.md) | Для каждого target region: `az vm list-skus --location <region> --size Standard_D2s_v5` и `az vm list-usage --location <region>` с выбором только quota fields. | Не подтверждены availability/restrictions и свободные family/total cores во всех регионах, включая временную Packer VM. | Считать peak отдельно по региону и добавить read-only preflight; не использовать старый destructive quota script [`provision/test_multi_region_quota.sh`](../provision/test_multi_region_quota.sh). | SKU разрешён, обе quota покрывают peak в каждом регионе и Packer не создаёт временный quota conflict. | **Unknown** |
| Backend | Entra auth включён, но backend содержит жёсткие legacy-координаты; имя storage account занято глобально, а runbook описывает другие legacy-координаты. `backend.hcl` и example отсутствуют. | [`terraform/versions.tf`](../terraform/versions.tf), [`terraform/.gitignore`](../terraform/.gitignore), [`runbooks/remote-state.md`](runbooks/remote-state.md), [`runbooks/redeploy-2026-05-09.md`](runbooks/redeploy-2026-05-09.md) | `az storage account check-name`; после разрешённого bootstrap — `az storage account show`, blob properties/container show с `--auth-mode login`, RBAC list с выводом только role name. | Нет переносимого backend для новой подписки; legacy docs смешивают local и remote state. | Отдельный Entra-only backend bootstrap, partial backend, gitignored `terraform/backend.hcl`, placeholder example, versioning/soft delete/HTTPS/TLS/RBAC; затем обновить runbooks. | Dedicated RG/StorageV2/container существуют, public blob/shared key выключены, versioning и soft delete включены, текущий principal имеет `Storage Blob Data Contributor`, keys не используются. | **Blocked** |
| Packer | Golden-image template публикует Gallery и managed image в RG `aegis-v4-az-r1`; build location — `southeastasia`. | [`packer/ubuntu-base.pkr.hcl`](../packer/ubuntu-base.pkr.hcl), [`runbooks/deploy.md`](runbooks/deploy.md) | Локально после gate checks: `packer fmt -check -diff`, `packer validate`; в Azure — только `az sig ... show/list` с безопасным query. | Terraform default r1 — `australiaeast`, но Packer использует ту же RG в другом регионе; gallery/RG должны быть созданы и импортированы вручную, а import сейчас запрещён. | Разнести image RG и Terraform RG либо синхронизировать location; автоматизировать gallery prerequisite безопасным PlanOnly/approved этапом; pin/checksum внешних загрузок и только CLI auth. | Validate зелёный, gallery/image-definition существуют, image version успешно replicated во все target regions, координаты Packer/Terraform совпадают. | **Blocked** |
| Terraform | Код описывает три RG/VNet/subnet, шесть peerings, пять VM, NIC/NSG, public IP и data disks. | [`terraform/azure.tf`](../terraform/azure.tf), [`terraform/inventory.tf`](../terraform/inventory.tf) | Локально после разрешения проверок: `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate`; online plan до gate не выполнять. | Backend/Packer prerequisites неразрешимы; `operator_ip` объявлен, но NSG его не использует; outputs отсутствуют, хотя runbooks используют `terraform output`; lockfile игнорируется. | Сначала закрыть backend/Packer/NSG/region cycle, затем привести variables/outputs/lockfile и получить add-only plan без replace/delete. | fmt/init/validate зелёные; plan содержит только ожидаемые additions; prerequisites разрешаются без import. | **Blocked** |
| Inventory generation | `local_file` генерирует hosts.ini, SSH config и пять host_vars с canonical groups, LUN и mount map. Файлы также лежат в рабочем дереве и могут быть stale. | [`terraform/inventory.tf`](../terraform/inventory.tf), [`ansible/inventory/`](../ansible/inventory/) | Локально: `ansible-inventory --graph` после генерации; parse host_vars; `ssh -F terraform/.generated/ssh_config -G az-storage` с подавленным выводом. | До apply нет независимой валидации; generated artifacts могут расходиться с Terraform; `UserKnownHostsFile=/dev/null` не даёт постоянной host identity. | Добавить preflight/parser и явную generated policy; сверять disk map, groups и bastion path; решить стратегию known_hosts. | Ровно пять узлов и нужные groups; private nodes используют bastion; LUN/mount map совпадает с attachments. | **Partial** |
| Ansible | `site.yml` запускает роли 01–07; app deploy роль 08 вынесена в `ansible/deploy.yml`; PG replication роль 09 запускается отдельными playbooks. | [`ansible/site.yml`](../ansible/site.yml), [`ansible/deploy.yml`](../ansible/deploy.yml), [`ansible/roles/`](../ansible/roles/), [`ansible/playbooks/pg/`](../ansible/playbooks/pg/) | Только локально: `ansible-playbook --syntax-check` и inventory parse; remote execution/check mode до gate запрещены. | Нет единообразного полного deployment flow; нет зафиксированного `requirements.yml` для используемых collections; ряд ролей и docs устарели относительно друг друга. | Зафиксировать collections/versions, объединить или явно задокументировать orchestration phases, добавить fail-fast/assert и локальный lint. | Syntax/lint зелёные; один утверждённый flow покрывает foundation, app, replication и post-check; повторный run идемпотентен. | **Partial** |
| WireGuard | Есть full-mesh template, key generation и deterministic overlay IP. Но template молча пропускает peer без collected public key; runtime handshake не подтверждён. | [`ansible/roles/05-overlay-network/tasks/main.yml`](../ansible/roles/05-overlay-network/tasks/main.yml), [`templates/wg0.conf.j2`](../ansible/roles/05-overlay-network/templates/wg0.conf.j2), [`adr/0004-wireguard-mesh-zero-trust.md`](adr/0004-wireguard-mesh-zero-trust.md), [`adr/0007-local-stateful-in-compose.md`](adr/0007-local-stateful-in-compose.md) | Сейчас — syntax/template inspection; после gate — только разрешённый `wg show`/handshake read check. | Нет assert на полный набор peer keys; private key попадает в Ansible memory/template path; приложения и stateful daemons не все слушают overlay; исторически зафиксирован нулевой peer runtime. | Сделать two-phase key collection с fail-fast, no-log для key material, согласовать underlay/NSG и bind всех нужных сервисов. | В конфиге каждого узла ровно четыре peer, свежие handshakes, stateful ports доступны только через overlay. | **Partial** |
| NSG | `nsg1` разрешает SSH и Grafana от `*`, internal rule разрешает широкий protocol/port range; public HTTP/HTTPS rules не описаны. | [`terraform/azure.tf`](../terraform/azure.tf), [`docs/ports.md`](ports.md), [`docs/topology.md`](topology.md) | Сравнить HCL/plan JSON с SSOT; после ресурсов — `az network nsg rule list` с name/port/protocol/access без IDs. | `operator_ip` не используется, SSOT и фактические правила расходятся; management/UI поверхность шире необходимого, ingress ports не согласованы. | Least-privilege matrix: SSH/Grafana operator-only, ingress 80/443 по policy, WireGuard underlay и east-west rules только нужным источникам. | Code, plan и ports SSOT совпадают; лишних public management ports нет. | **Blocked** |
| Storage | Terraform создаёт десять Premium data disks и attachments; Ansible строит partitions/LVM/RAID/mounts. ADR и часть storage docs всё ещё описывают старые LUN; EP фиксирует SCSI race. | [`terraform/azure.tf`](../terraform/azure.tf), [`terraform/inventory.tf`](../terraform/inventory.tf), [`ansible/roles/01-storage/tasks/main.yml`](../ansible/roles/01-storage/tasks/main.yml), [`runbooks/redeploy-2026-05-09.md`](runbooks/redeploy-2026-05-09.md), [`adr/0002-disk-isolation-per-database.md`](adr/0002-disk-isolation-per-database.md) | Сейчас — статически сверить disk/LUN map; после gate — read-only `az disk/vm show` и host `lsblk/df` через разрешённый flow. | Runtime mounts/RAID не доказаны; документация drift; backup receiver не подключён к реальному WAL-G/restore flow. | Устранить silent skip/SCSI race, сделать mdadm config идемпотентным, синхронизировать ADR/SSOT, доказать mounts и backup path. | Все attachments/LUN/mounts совпадают, RAID/LVM переживают reboot, повторный run не меняет готовую storage layout, restore rehearsal пройден. | **Partial** |
| PostgreSQL | Native PG16 на `az-db` настраивается по overlay и создаёт роль/БД; Compose также содержит local PG master. | [`ansible/roles/06-stateful-tier/tasks/main.yml`](../ansible/roles/06-stateful-tier/tasks/main.yml), [`docker-compose.yml`](../docker-compose.yml), [`adr/0007-local-stateful-in-compose.md`](adr/0007-local-stateful-in-compose.md) | Static SQL/config review; после gate — `pg_isready`, read-only schema/role checks без вывода passwords. | Demo использует два PG мира; local credential tracked; native bind/auth and data mount not runtime-proven; current ledger table is not full double-entry journal. | Выбрать explicitly local demo или completed cutover, убрать plaintext, finish schema/constraints/migrations and auth, prove data location. | `/ready`, domain writes, idempotency and ledger invariants green against intended primary; no split-brain or hidden local fallback. | **Partial** |
| Replication | Role 09 и cutover playbooks существуют отдельно: setup, verify, promote, post-promote, repoint. Они не входят в `site.yml` и не имеют dedicated runbook. | [`ansible/roles/09-pg-replication/tasks/main.yml`](../ansible/roles/09-pg-replication/tasks/main.yml), [`ansible/playbooks/pg/`](../ansible/playbooks/pg/), [`epics/EP-002-postgres-overlay.md`](epics/EP-002-postgres-overlay.md) | До gate — только static YAML/shell review; после gate — отдельный approved rehearsal with read-only evidence and explicit mutation approval. | Setup wipes standby data dir; cutover deletes old container/volume; no tested failback/reverse replication; some checks put password in command environment; remote Compose drifts from Git. | Сделать formal runbook, preflight/backup gate, keep old primary during acceptance window, remove password leakage, rehearse promote/repoint/failback. | Streaming/LSN/read-only checks green, promote is repeatable, clients repointed, rollback/failback and restore meet stated RTO/RPO. | **Blocked** |
| Kafka | Native single-node KRaft is configured on `az-kafka`; local Compose runs ZooKeeper Kafka. Producer/tx-writer use a fixed broker endpoint while normalizer uses local broker. | [`ansible/roles/06-stateful-tier/tasks/main.yml`](../ansible/roles/06-stateful-tier/tasks/main.yml), [`docker-compose.yml`](../docker-compose.yml), [`docs/PROJECT_PLAN.md`](PROJECT_PLAN.md) | Static listener/topic/config review; after gate — read-only broker metadata/consumer lag queries. | Hybrid KRaft/ZooKeeper topology, no topic provisioning/contract registry, no TLS/auth, single broker, no runtime lag evidence. | Separate local/distributed profiles, choose one broker topology per stage, provision/version topics, add auth/TLS and lag/readiness checks. | Producer→consumer path uses intended broker, topics/contracts are versioned, lag and recovery behavior are demonstrated. | **Partial** |
| etcd | Native etcd is installed on `az-etcd`, but config listens/advertises on localhost and application does not call it. | [`ansible/roles/06-stateful-tier/tasks/main.yml`](../ansible/roles/06-stateful-tier/tasks/main.yml), [`docs/PROJECT_PLAN.md`](PROJECT_PLAN.md), [`docs/ports.md`](ports.md) | Static config review; after gate — read-only endpoint/member health check through approved overlay path. | Target leader-election path is unavailable remotely; single-node etcd has no HA/auth/TLS and is not part of current app flow. | Bind to overlay with least-privilege firewall, configure client URLs/auth/TLS, integrate one real lock/election use case or label it explicitly out of demo scope. | Intended client can acquire/release a lock, endpoint is overlay-only, health and failure behavior are demonstrated. | **Blocked** |
| MongoDB | Native MongoDB is installed on `az-db`, while normalizer uses local Compose Mongo. Native bind/auth/replication/backup are not configured. | [`ansible/roles/06-stateful-tier/tasks/main.yml`](../ansible/roles/06-stateful-tier/tasks/main.yml), [`docker-compose.yml`](../docker-compose.yml), [`adr/0007-local-stateful-in-compose.md`](adr/0007-local-stateful-in-compose.md) | Static config review; after gate — `mongosh` ping/read-only status without credentials in output. | Target overlay flow is not wired; no auth/replica set/offsite backup; Compose publishes Mongo port. | Choose local demo or migrate to native Mongo, configure overlay bind/auth, replica/backup policy and close exposed port. | Raw event write/read and restore test succeed against declared primary; no anonymous/direct public path. | **Partial** |
| Redis | Native Redis is installed but stateful applications use local Compose Redis. Native bind/password/persistence are not configured. | [`ansible/roles/06-stateful-tier/tasks/main.yml`](../ansible/roles/06-stateful-tier/tasks/main.yml), [`docker-compose.yml`](../docker-compose.yml), [`epics/EP-001-phase-3-stateful-tier.md`](epics/EP-001-phase-3-stateful-tier.md) | Static config review; after gate — read-only ping/config subset with values suppressed. | No completed overlay cutover, no auth/ACL, and no tested persistence/restore; UFW source rules are broader than target policy. | Configure auth/ACL, overlay bind and persistence/backup; move matcher consistently or explicitly keep local profile. | Matcher idempotency/match flow, failover and persistence checks pass with no unauthenticated access. | **Partial** |
| Docker Compose | Defines local PG, Redis, Mongo, ZooKeeper, Kafka and five Python services; role 08 deploys it separately with `build: always`. | [`docker-compose.yml`](../docker-compose.yml), [`ansible/roles/08-app-deploy/tasks/main.yml`](../ansible/roles/08-app-deploy/tasks/main.yml), [`runbooks/deploy-services.md`](runbooks/deploy-services.md) | Local only: `docker compose -f docker-compose.yml config --quiet` (not run in stage 0). | Tracked credential, direct published ports, hybrid broker endpoints, no etcd, no resource limits, docs still call it three-service Phase 2. | Split local/distributed profiles, externalize secrets/endpoints, close direct ports, align Kafka and health/readiness, use build policy instead of unconditional rebuild. | Config is valid and secret-free; all declared dependencies are explicit; health/readiness and deterministic E2E are green. | **Partial** |
| Приложение | Five FastAPI prototypes cover independent slices: ledger API, matcher, normalizer, producer and tx-writer. Full target eight-service reconciliation flow is absent. | [`app/README.md`](../app/README.md), [`app/ledger-api/main.py`](../app/ledger-api/main.py), [`app/normalizer/main.py`](../app/normalizer/main.py), [`app/matcher/main.py`](../app/matcher/main.py), [`app/tx-writer/main.py`](../app/tx-writer/main.py) | Local static AST/compile check; future unit/E2E tests with synthetic tenant data and no cloud. | No tests; flat ledger is not complete double-entry; normalizer can return accepted after downstream failure; no auth/RLS/schema evolution; missing ingest/report/alert/archive services. | Define one honest demo scope, implement deterministic E2E and error semantics, add security/data invariants and document deferred services. | One command proves request→event→storage→match/idempotency and metrics; failures are visible and non-zero. | **Partial** |
| Nginx | Role installs and starts Nginx but no managed reverse-proxy/TLS config exists. | [`ansible/roles/06-stateful-tier/tasks/main.yml`](../ansible/roles/06-stateful-tier/tasks/main.yml), [`ARCHITECTURE.md`](../ARCHITECTURE.md), [`docs/ports.md`](ports.md) | Static search for `proxy_pass`/upstreams/TLS; future local `nginx -t` on rendered config. | L7 ingress, TLS termination, routing and rate limiting are not implemented; NSG also lacks coherent 80/443 rules. | Add versioned config/templates, TLS policy, upstream health-gates and close direct app ports. | Nginx terminates HTTPS and routes only approved endpoints; direct app ports are closed; smoke test passes. | **Blocked** |
| Monitoring | VictoriaMetrics, Grafana, node_exporter and node scrape template exist; dashboard downloads can be ignored on failure. | [`ansible/roles/07-observability/tasks/main.yml`](../ansible/roles/07-observability/tasks/main.yml), [`templates/prometheus.yml.j2`](../ansible/roles/07-observability/templates/prometheus.yml.j2) | Static template review; future read-only target/HTTP checks after gate. | Only host metrics are scraped; app/stateful exporters and Aegis dashboard/alerts are missing; public UI policy is inconsistent. | Add app/stateful targets, dashboard in repo, alerts, checksums and access control. | All intended targets are up; dashboard shows business pipeline and a test alert fires safely. | **Partial** |
| Secrets | PG-related values are Ansible Vault encrypted; Compose and some replication paths still carry demo credentials or interpolate them into commands. | [`ansible/inventory/group_vars/all.yml`](../ansible/inventory/group_vars/all.yml), [`docker-compose.yml`](../docker-compose.yml), [`ansible/playbooks/pg/`](../ansible/playbooks/pg/) | Redacted secret scan that reports paths/line numbers only; never print variable values or vault content. | Tracked plaintext credential and no consistent injection/rotation policy; command-line/env handling can leak values. | Remove tracked values, use Vault or external secret store, add rotation/runbook and CI scanning, keep `no_log` around all credential-bearing tasks. | Redacted scan clean; no secrets in Git/logs/argv; rotation and least-privilege access are demonstrable. | **Blocked** |
| CI/CD | No workflow files, registry pipeline or gated deployment are present; EP-003 is open. | [`epics/EP-003-app-deploy-automation.md`](epics/EP-003-app-deploy-automation.md), repository absence of `.github/` workflows | `git ls-files` over CI paths and local YAML parser; no cloud deploy. | Manual rsync/scp/SSH remains in runbook; no build/test/scan/PlanOnly/approval pipeline. | Implement local/static CI first, immutable artifacts and OIDC/short-lived identity; require deployment approval. | PR checks green; artifact digest and release manifest recorded; deploy and rollback gates are explicit. | **Blocked** |
| Smoke tests | Runbooks describe manual health/domain curls and Compose healthchecks exist. No test/smoke suite is tracked. | [`runbooks/deploy-services.md`](runbooks/deploy-services.md), [`docker-compose.yml`](../docker-compose.yml), absence of `tests/`/smoke scripts | Static inventory of tests; future local deterministic E2E only. | No single non-zero smoke command; some healthchecks are liveness-only and normalizer hides downstream errors. | Add local smoke suite for readiness, idempotency, Kafka→PG, normalization failures, matcher outcomes and metrics. | One command produces a redacted report and fails on any dependency or data invariant violation. | **Partial** |
| Rollback | Compose `down` is documented as rollback; PG cutover keeps a remote backup but then removes old container/volume. | [`runbooks/deploy-services.md`](runbooks/deploy-services.md), [`ansible/playbooks/pg/cutover_repoint.yml`](../ansible/playbooks/pg/cutover_repoint.yml) | Static tabletop review only before gate; no destructive rehearsal now. | No immutable previous release, schema compatibility, failback or tested data rollback; current cleanup removes fallback. | Version images/digests and manifests, separate app/data rollback, retain old primary during acceptance window, rehearse failback/restore. | Previous release restores within RTO without data loss and passes smoke checks. | **Blocked** |
| Destroy | Teardown runbook exists and is explicitly destructive, but mixes legacy local-state assumptions and direct auto-approved deletions. | [`runbooks/deploy.md`](runbooks/deploy.md), [`runbooks/remote-state.md`](runbooks/remote-state.md) | Static destructive-command audit now; later separate PlanOnly preview with exact targets. | No scope guard, backup gate or backend/gallery protection; policy forbids mutations before stop phrase. | Add WhatIf/PlanOnly wrapper, exact target allowlist, backend/gallery exclusion and explicit approval gate. | Preview exactly matches intended resources, backend/backups are protected, and no orphaned billable resources remain. | **Partial** |

## Главные стоп-факторы

1. Backend непереносим и ссылается на недоступные/противоречивые координаты.
2. Packer bootstrap конфликтует с Terraform по RG/location и требует ручного
   prerequisite/import.
3. NSG расходится с `docs/ports.md` и не использует `operator_ip`.
4. Runtime WireGuard, mounts, quotas и remote state ещё не доказаны read-only
   evidence.
5. Stateful слой гибридный; replication/cutover отдельны, не прошли rehearsal.
6. Nginx, secrets, CI/CD, application tests и rollback не достигают demo gate.

До закрытия этих пунктов walkthrough следует рассказывать как честный разбор
прототипа и roadmap, а не как утверждение, что production-like deployment уже
готов.

## Финальные acceptance criteria конечной поставки

Этот раздел фиксирует дополнительные требования к следующим подготовительным
этапам. Они не считаются выполненными на этапе 0 и не разрешают cloud deployment.

| Область | Acceptance criteria |
|---|---|
| Git delivery | Все подготовительные изменения находятся в локальной ветке `prep/deployment-readiness`, параллельной `main`; `main` не изменён; push выполняется только после отдельного подтверждения пользователя. |
| Единый оркестратор | Существует `scripts/aegis.ps1` с действиями `Preflight`, `Plan`, `Deploy`, `Verify`, `Status`, `Destroy`; неизвестное действие завершается ошибкой; `Deploy` и `Destroy` имеют раздельные code paths и подтверждения. |
| Безопасный Plan/WhatIf | `Preflight` и `Plan` не изменяют Azure, Terraform state, VM, сети, диски или контейнеры; WhatIf/PlanOnly явно показывает scope, prerequisites, blockers и ожидаемые ресурсы; destructive actions в PlanOnly отсутствуют. |
| Explicit Deploy approval | `Deploy` не запускается без явного интерактивного подтверждения (например, `-ConfirmDeploy` плюс typed confirmation); отсутствие подтверждения даёт non-zero exit и не выполняет ни одного mutation. |
| Идемпотентность и resume | Deploy разбит на именованные stages с preconditions/postconditions, checkpoint/state marker и безопасным resume после сбоя; повторный запуск пропускает подтверждённые стадии и не дублирует ресурсы. |
| WSL2/Ansible | Оркестратор проверяет WSL2 distribution, передаёт только необходимые параметры безопасным способом и запускает Ansible внутри WSL2; remote Ansible execution недоступен из PlanOnly/WhatIf; exit codes и interrupted runs корректно обрабатываются. |
| Verify/Status | `Verify` выполняет только объявленные read-only проверки, а `Status` показывает stage, last result, timestamps и blockers без IDs, токенов, ключей, email или credential values. |
| Destroy separation | `Destroy` не вызывается из `Deploy`, не наследует deploy confirmation, требует отдельного явного подтверждения и отдельного PlanOnly preview с точным allowlist scope; backend, backups и защищённые ресурсы исключены по умолчанию. |
| Логи и summary | Каждый запуск пишет timestamped log и redacted итоговый deployment summary: stages, exit codes, duration, resources by logical name, warnings и next action; секреты и полные command lines с credentials не сохраняются. |
| VS Code integration | Создана VS Code Task с label `Aegis — Demo Deploy`, которая вызывает только безопасный orchestrator entrypoint, показывает подтверждение и не подменяет Plan/Deploy safety gates. |
| Документация поставки | Созданы и взаимно связаны `PROJECT_GUIDE.md`, `DEPLOYMENT_GUIDE.md`, `DEMO_RUNBOOK.md`, `PRESENTATION.md`, `TROUBLESHOOTING.md`, `QUICK_REFERENCE.md`, `ROLLBACK_AND_DESTROY.md`; в каждом значимом документе есть frontmatter, scope, prerequisites, safety gate и ссылки на SSOT. |
| Презентация | `PRESENTATION.md` содержит готовые варианты на 5, 10 и 15 минут с таймингом, demo checkpoints, fallback при недоступном runtime и явным разделением current prototype/target architecture. |
| Вопросы аудитории | В документации есть вопросы аудитории и короткие evidence-based ответы по business goal, пяти VM, Terraform/Packer/Ansible/WSL2, WireGuard, stateful split, secrets, quota, rollback и ограничениям HA. |
| Финальное локальное ревью | Перед поставкой выполняются локальные syntax/static checks для PowerShell, WSL/Ansible wiring, VS Code JSON и Markdown links; затем `git diff --check`, redacted secret scan, полный diff review и `git status`. Cloud deployment, `terraform apply/destroy/import`, Packer build, remote Ansible, `docker compose up`, commit и push в финальном ревью не выполняются. |

## Stage 1 review results

Выполнены только локальные изменения и статический review; Azure CLI с изменением
состояния, Terraform apply/destroy/import, Packer build, remote Ansible и запуск
Docker Compose не выполнялись.

- Compose больше не содержит tracked пароль: PostgreSQL требует обязательную
  переменную окружения, а `.env.example` содержит только безопасный placeholder;
  локальные `.env`/secret-файлы добавлены в ignore.
- Backend переведён в partial-конфигурацию с Entra auth; реальный `backend.hcl`
  остаётся локальным артефактом будущего одобренного bootstrap.
- `operator_ip` валидируется как IPv4 CIDR; NSG переведены на NIC-level правила
  с operator-only SSH/Grafana, public 80/443 и ограниченным WireGuard underlay.
- Packer location и image coordinates параметризованы, canonical default r1 —
  `australiaeast`; build намеренно не запускался.
- Удалён stale `vault_password_file`; добавлен `ansible/requirements.yml` для
  фактически используемых collections.

Оставшиеся блокеры: approved backend bootstrap, quota/SKU и runtime evidence,
создание/публикация gallery image, remote deployment, stateful cutover,
Nginx/application/monitoring/CI/CD/secrets/rollback gates. Результаты локальных
проверок фиксируются в итоговом отчёте этого этапа только после их запуска.

## Stage 2 fast-track results

Добавлены `scripts/aegis.ps1` и `.vscode/tasks.json`. Оркестратор содержит
действия Preflight, Plan, Deploy, Verify, Status и Destroy, checkpoint/resume
каркас, redacted logs/summary под `.aegis/`, WSL path conversion и явные
подтверждения `DEPLOY AEGIS`/`DESTROY AEGIS`. В той Stage 2 ревизии
PlanOnly/WhatIf ещё не запускал Terraform plan; актуальное Stage 3 поведение
описано ниже. Docker CLI отмечается как optional.

Локально подтверждены PowerShell parser syntax, tasks JSON и `git diff --check`.
Preflight остановился на ожидаемом dirty working tree; Deploy/Destroy без
подтверждающих флагов завершились отказом. Фактические Deploy/Destroy,
Terraform apply/destroy/import, Packer build, remote Ansible и Docker Compose
не выполнялись.

Stage 2 остаётся **NOT READY** до закрытия backend/image/runtime prerequisites,
до чистого рабочего дерева перед реальным preflight и до отдельного разрешения
deployment gate.

### Terraform validation blocker resolution

`terraform init -backend=false` успешно завершён; создан
`terraform/.terraform.lock.hcl`, который сохраняется в ветке. Исправлено
детерминированное объединение VNet CIDR через `setunion` → `tolist` → `sort`.
После `terraform fmt -recursive` и `terraform fmt -check -recursive` команда
`terraform validate` завершилась успешно: **Success! The configuration is valid.**

Повторная историческая Stage 2 проверка: parser и tasks JSON — PASS; Preflight
корректно остановился на dirty working tree; прежний `Plan -WhatIf` завершён без Terraform plan;
Deploy без `ConfirmDeployment` и Destroy без `ConfirmDestroy` завершились
ненулевым кодом. `git diff --check` — PASS.

## Stage 3 deployment results

Демонстрационная инфраструктура **READY** на 2026-07-18:

- Terraform создал пять VM в трёх регионах; r3/storage перенесён в `eastasia`
  согласно ADR-0008.
- Backend использует Entra ID; gallery и Packer image version сохранены.
- Gallery version четырёх основных VM закреплена явным Terraform-параметром;
  автоматический переход на новый `latest` исключён.
- Saved migration plan был ограничен пустым r3 scope/peerings; четыре VM были
  `no-op`. Post-Verify plan завершился `No changes`.
- Текущий `Action Plan` выполняет online read-only prerequisite checks и
  сохранённый Terraform plan; preview никогда не вызывает apply/build/import.
- Generated inventory содержит ровно пять canonical nodes; SSH readiness прошёл
  для всех узлов.
- `site.yml` и `deploy.yml` завершились с `failed=0`, `unreachable=0`.
- `verify.yml` подтвердил WireGuard full mesh, Node Exporter, RAID5/mount,
  observability services, десять Compose services и allowlisted Nginx
  health/readiness; прямые app ports привязаны только к loopback, а legacy
  SimpleHTTP sandbox удалён.
- Runtime credentials сгенерированы вне репозитория в WSL file mode 0600;
  значения отсутствуют в Git, Terraform state и deployment output.

Непроизводственные ограничения из Stage 0 (HA, CI/CD, TLS, replication rehearsal)
остаются roadmap и не блокируют согласованный demonstration scope.
