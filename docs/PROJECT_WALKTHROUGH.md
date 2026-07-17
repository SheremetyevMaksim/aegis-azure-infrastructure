---
title: Walkthrough — архитектура и демонстрационная раскатка Aegis
status: draft
audience: [reviewers, ops, contributors]
last_verified: 2026-07-17
related:
  - ../README.md
  - ../ARCHITECTURE.md
  - PROJECT_PLAN.md
  - DEPLOYMENT_READINESS.md
  - RULES.md
  - runbooks/deploy.md
  - runbooks/deploy-services.md
  - adr/0007-local-stateful-in-compose.md
  - epics/EP-001-phase-3-stateful-tier.md
  - epics/EP-002-postgres-overlay.md
  - epics/EP-003-app-deploy-automation.md
---

# Walkthrough Aegis

## Как пользоваться этим документом

Этот текст готовит владельца к демонстрации и одновременно отделяет обещанную
архитектуру от того, что текущий код действительно доказывает. До точной фразы
пользователя **«Начинаем демонстрационную раскатку»** запрещены cloud mutations,
`terraform apply/destroy/import`, Packer build, Ansible remote execution,
`docker compose up` и публикация Git-изменений. Поэтому описанные ниже команды
для mutating-этапов являются будущей последовательностью, а не выполненными
действиями.

Для каждого этапа нужно показывать три вещи: что меняется, зачем это нужно и чем
доказывается результат. Если доказательство отсутствует, правильная формулировка
на демо — «это следующий gate», а не «это уже работает».

## 1. Бизнес-задача Aegis

Aegis — B2B-платформа reconciliation для банков, PSP, эквайеров и других
финтех-компаний. Внешний поставщик присылает settlement-файл или поток, а данные
могут отличаться форматом, timezone, rounding, комиссиями и external reference.
Без автоматизации сверка превращается в ручной Excel-процесс, где discrepancy
обнаруживается поздно и дорого.

Платформа должна:

1. принять feed с tenant/source контекстом;
2. сохранить неизменяемый raw event для аудита;
3. нормализовать разные форматы в каноническую транзакцию;
4. сделать double-entry запись в ledger с ACID-инвариантами;
5. сопоставить фактическую транзакцию с ожидаемой;
6. быстро показать `matched` или `discrepancy` и сохранить audit trail;
7. обеспечить идемпотентность, наблюдаемость и восстановление.

Текущий репозиторий — capstone-прототип: отдельные куски этого пути уже
реализованы, но полный distributed product flow и production-grade guarantees ещё
не закрыты. Это важный тезис для честной демонстрации.

## 2. Пять VM и границы ответственности

| VM | Tier/регион | Роль сейчас | Целевая роль | Главный риск |
|---|---|---|---|---|
| `az-app` | ingress-tier, r1 | Public IP, локальный Compose, runtime, node metrics; Nginx только установлен | Nginx, stateless API/workers, Grafana/VictoriaMetrics | public surface и локальный stateful fallback |
| `az-db` | stateful-tier, r1 | Native PostgreSQL/MongoDB/Redis на выделенных дисках; PG может быть replication standby | Primary stateful tier через WG overlay | mounts, bind/auth, cutover и отсутствие HA |
| `az-kafka` | messaging-tier, r2 | Single-node Kafka KRaft на JBOD | Event backbone для сервисов | single broker, auth/TLS и hybrid local Kafka |
| `az-etcd` | coordination-tier, r2 | Single-node etcd, сейчас слушает localhost | Distributed lock/leader election | remote client path не подключён, нет HA |
| `az-storage` | storage-tier, r3 | RAID5/LVM mount подготовлен Ansible-ролью | Backup/archive receiver и DR target | backup/restore не доказаны, RAID не заменяет offsite backup |

Почему не одна большая VM: I/O-профили и blast radius различаются. PostgreSQL,
MongoDB и Redis получают отдельные managed disks (ADR-0002), Kafka — свои JBOD,
а storage вынесен в другой регион. Это демонстрация изоляции и multi-region
trade-off, а не утверждение о production HA: etcd и Kafka остаются single-node,
а stateful HA отложен.

## 3. Сеть и Zero-Trust

Terraform создаёт три VNet, три subnet и шесть двунаправленных peering-объектов.
WireGuard поверх underlay формирует deterministic overlay: адрес узла зависит от
порядка в `azure_nodes`. У каждого узла keypair и по одному peer на остальные
четыре узла. `AllowedIPs` — overlay `/32`, endpoint — адрес пира в underlay.

Идея Zero-Trust: VNet connectivity сама по себе не даёт доступа к базам; сервисы
должны слушать только overlay, а UFW/NSG ограничивают underlay и management
поверхность. В текущем коде это ещё не единый invariant: NSG допускает слишком
широкие правила, часть stateful daemons слушает localhost, а Nginx ingress не
настроен. Это один из первых вопросов ревьюера.

## 4. Два data-flow: текущий и целевой

### 4.1 Что реально можно объяснять как текущий prototype

```mermaid
flowchart LR
  P[producer на az-app] -->|overlay broker endpoint| K[Kafka KRaft на az-kafka]
  K --> W[tx-writer на az-app]
  W -->|local Docker DNS| LPG[(Compose PostgreSQL на az-app)]
  LPG -. streaming replication .-> SPG[(Native PostgreSQL на az-db)]
  LA[ledger-api] --> LPG
  M[matcher] --> LR[(Compose Redis)]
  N[normalizer] --> LK[Compose Kafka]
  N --> LM[(Compose MongoDB)]
  N --> LR
```

Это гибрид, а не полная целевая сеть:

- `producer` и `tx-writer` направлены к native Kafka через overlay;
- `tx-writer` пишет в локальный Compose PostgreSQL;
- отдельные PG playbooks реплицируют local PG в native PG на `az-db`;
- `ledger-api` остаётся на local PG;
- `matcher` использует local Redis;
- `normalizer` использует local Compose Kafka/Mongo/Redis;
- etcd и Nginx не являются частью доказанного request path.

На демо это следует называть «несколькими проверяемыми срезами Phase 2/2.5», а
не готовой eight-service production-платформой.

### 4.2 Целевой flow из product plan

```mermaid
sequenceDiagram
  participant T as Tenant
  participant NG as Nginx/ingress
  participant I as ingest-api
  participant R as Redis
  participant K as Kafka
  participant N as normalizer
  participant M as MongoDB
  participant L as ledger-service
  participant P as PostgreSQL
  participant E as etcd
  participant A as alerter/report

  T->>NG: HTTPS feed
  NG->>I: authenticated request
  I->>R: idempotency SETNX
  I->>K: RawFeedReceived
  N->>K: consume/produce NormalizedTxn
  N->>M: raw/audit event
  L->>P: serializable double-entry transaction
  L->>K: LedgerCommitted
  L->>E: lock/election where needed
  A->>K: Match/Discrepancy events
  A-->>T: webhook/report/audit result
```

В этом flow каждая стрелка — сетевой вызов по intended overlay path. Сейчас это
target design: часть сервисов отсутствует, Nginx не маршрутизирует, etcd не
используется, а ledger-прототип хранит одну строку с debit/credit вместо полного
double-entry journal.

## 5. Зачем нужен каждый инструмент

| Инструмент | Граница ответственности | Что он не делает |
|---|---|---|
| Azure CLI | Login/context, безопасный read-only preflight, resource inspection | Не должен быть ручным substitute для IaC и не меняет cloud до gate |
| Packer | Собирает immutable Ubuntu image с LVM, WireGuard, Docker, Kafka/runtime dependencies | Не создаёт полную application topology |
| Terraform | RG/VNet/subnet/peering/NSG/NIC/PIP/VM/disks и generated inventory | Не конфигурирует пакеты/БД внутри VM |
| Ansible | OS/kernel/storage/UFW/WireGuard/stateful/observability и app deploy role | Не заменяет Terraform и не должен запускаться remote до gate |
| WireGuard | Encrypted identity/transport plane между узлами | Не заменяет application auth, secret rotation или HA |
| Docker Compose | Локальный Phase 2 packaging и временный stateful fallback | Не является distributed orchestrator и не доказывает production rollout |
| PostgreSQL | ACID ledger/source of truth и streaming replication path | Текущий прототип ещё не реализует полный double-entry/HA |
| MongoDB | Raw/audit и read-model data | Сейчас native path не подключён к normalizer |
| Redis | Idempotency, hot matching state, rate limits | Не должен быть единственным durable source of truth |
| Kafka | Асинхронные event contracts и decoupling | Single broker не даёт HA |
| etcd | Lock/leader-election coordination | Сейчас приложение его не использует |
| VictoriaMetrics/Grafana | Metrics, dashboards, operational signal | Не исправляют отказ и не заменяют backup/alert policy |
| Nginx | Planned TLS/L7 ingress, routing и rate limiting | Сейчас только установлен, config отсутствует |

## 6. Полный deployment flow с gates

Каждый state-changing этап запускается только после стоп-фразы и отдельного
подтверждения scope. В этой ветке выполняется только подготовка документов.

### Stage 0 — repository and safety gate

Что объяснить:

- рабочее дерево должно быть чистым;
- работа ведётся в `prep/deployment-readiness`, не в `main`;
- `AGENTS.md` запрещает mutations до стоп-фразы;
- secret values, tenant/subscription identifiers и credentials не печатаются;
- readiness map — источник текущих blockers.

Проверка после этапа: локально `git status --short --branch`, затем просмотр
diff и `git diff --check`. В текущем этапе runtime commands намеренно не
выполняются.

### Stage 1 — safe Azure preflight

Сначала оператор проверяет только выбранные поля: активный enabled context,
права, provider registration, отсутствие неожиданных ресурсов, доступность
регионов/SKU/quota и глобальную доступность backend account name. Не выводятся
полный `az account show`, IDs, email или credentials.

Критерий: подписка и quota подтверждены read-only, региональный peak посчитан
отдельно для каждого региона, backend name available. Если quota или account name
не проходят, дальше не идти.

### Stage 2 — remote Terraform backend

Backend должен переживать teardown основной инфраструктуры. Отдельная backend RG
содержит StorageV2 Standard_LRS, container `tfstate`, HTTPS/TLS policy, public blob
OFF, blob versioning и soft delete. Доступ Terraform — Microsoft Entra ID с RBAC
`Storage Blob Data Contributor`; access keys не используются.

Репозиторий должен содержать partial `azurerm` backend с
`use_azuread_auth = true`, а конкретные coordinates — только в локальном
gitignored `terraform/backend.hcl`. После создания backend owner показывает
только безопасные properties и наличие container/role.

Критерий: `backend.hcl` не попадает в Git, example не содержит реальных
идентификаторов, а init с `-backend-config=backend.hcl` видит remote state без
shared key. До этого Terraform deployment block считается открытым.

### Stage 3 — image prerequisite

Packer строит golden image до создания VM. Сначала должна существовать Compute
Gallery и image definition. Важно выбрать одну модель координат:

- image RG и Terraform RG разделены; или
- их location совпадает и Terraform не пытается заменить уже существующую RG.

Текущий Packer location и Terraform default r1 расходятся, поэтому это blocker,
а не мелкая настройка. `packer fmt/validate` — локальные проверки; build и
replication — только после gate.

Критерий: image version успешно создана и replicated в target regions; Terraform
data source видит именно эту gallery без ручного import.

### Stage 4 — Terraform topology

После backend/image prerequisite Terraform планирует:

- 3 resource groups;
- 3 VNets и 3 subnets;
- 6 bidirectional VNet peerings;
- 3 NSG и subnet associations;
- 5 NIC;
- 1 static public IP для `az-app`;
- 5 Linux VM;
- 10 Premium data disks и 10 attachments;
- локальные inventory/SSH/host_vars files.

Сначала выполняются `fmt`, offline init/validate и просмотр add-only plan. Нельзя
принимать plan с неожиданным `replace`, `destroy`, legacy import или Packer RG
replacement. Нельзя печатать plan sections, содержащие credentials или private
material.

Критерий: plan соответствует именно этому scope, operator source restrictions и
public surface совпадают с `docs/ports.md`, а backend lock используется через
Entra ID.

### Stage 5 — generated inventory

Terraform формирует `hosts.ini`, SSH config и host_vars. В inventory должны быть
канонические группы `app_nodes`, `db_nodes`, `kafka_nodes`, `etcd_nodes`,
`storage_nodes`, `azure_nodes`, `stateful` и `private_nodes`. Private hosts идут
через `az-app` ProxyJump; только `az-app` имеет public IP.

Проверка: локально parse inventory graph и host_vars, проверить соответствие LUN
attachments, mount points и deterministic overlay order. Не редактировать generated
host_vars вручную без изменения Terraform SSOT.

### Stage 6 — Ansible foundation

`site.yml` выполняет foundation в таком порядке:

1. `01-storage` — rescan, LUN resolution, partitions/LVM/RAID/mounts;
2. `02-kernel` — swap, modules, THP и sysctl tuning;
3. `05-overlay-network` — keypair, facts и `wg0.conf`;
4. `03-security` — UFW, SSH hardening, auditd;
5. `04-runtime` — Docker/containerd на app node;
6. `06-stateful-tier` — native PostgreSQL/MongoDB/Redis/Kafka/etcd и Nginx;
7. `05-app-sandbox` — systemd sandbox;
8. `07-observability` — VictoriaMetrics/Grafana/node_exporter.

До remote execution допустимы только local syntax/lint checks. После разрешения
run важно прогнать все узлы одной orchestration-сессией: WireGuard template
зависит от host facts всех peers. Проверки после run: failed=0, storage mounts,
UFW policy, sshd hardening, service status и отсутствие skipped critical tasks.

### Stage 7 — WireGuard and network proof

Проверить, что каждый узел имеет четыре peers, endpoints соответствуют underlay,
а handshakes свежие. Затем доказать negative case: VNet path без WG key не открывает
stateful port. Проверка должна быть read-only и не печатать keys.

Если peer keys не собраны, mesh нельзя считать готовым: template должен fail-fast,
а не тихо уменьшать mesh.

### Stage 8 — stateful services

Проверить заявленные mounts и ownership, затем bind/auth:

- PostgreSQL — overlay-only `listen_addresses`, `pg_hba`, role/database и disk;
- MongoDB — overlay bind, auth/replica/backup policy;
- Redis — overlay bind, ACL/password, persistence;
- Kafka — один согласованный режим (KRaft или local ZooKeeper profile), listener,
  advertised address и topics;
- etcd — overlay client URL, auth/TLS и проверяемый lock;
- storage — RAID/LVM mount и backup receiver.

Нельзя называть installation готовой только потому, что systemd unit active:
нужен application-level readiness и restore evidence.

### Stage 9 — application deployment

Текущий flow: отдельный `ansible/deploy.yml` запускает role 08, синхронизирует
`app/` и Compose в `/opt/aegis-app` и вызывает Compose. Это ещё не включено в
основной `site.yml`; EP-003 открыт. `build: always` делает повторный run менее
идемпотентным.

Безопасная последовательность после gate:

1. проверить rendered Compose config;
2. убедиться, что secret injection не раскрывает values;
3. собрать immutable image/tag и записать release manifest;
4. поднять сервисы с readiness gate;
5. дождаться health для всех объявленных containers;
6. выполнить domain smoke: ledger idempotency, matcher match/discrepancy,
   producer→Kafka→tx-writer→PG и normalizer error path.

До исправления Nginx и direct-port policy это можно показывать только как
внутренний prototype, не как внешний secure ingress.

### Stage 10 — PostgreSQL replication setup

В репозитории есть отдельная роль 09. Её смысл — сделать Compose PostgreSQL на
`az-app` временным primary и native PostgreSQL на `az-db` standby:

1. master должен иметь `wal_level=replica`, WAL senders и replication `pg_hba`;
2. создать `replicator` с Vault-backed password;
3. на standby проверить guard `standby.signal`;
4. остановить native PG и получить пустой/подходящий data directory;
5. выполнить `pg_basebackup -R` по WG endpoint;
6. запустить standby и проверить `pg_stat_replication`, LSN lag и read-only;
7. остановить producer только в рамках согласованного verification window.

Это не HA: один standby и ручной promotion. Setup может уничтожить standby data
directory, поэтому backup/approval gate обязателен. Role не входит в `site.yml` и
должна запускаться отдельным, документированным этапом.

### Stage 11 — PostgreSQL cutover/promotion

Cutover — отдельная state transition, а не обычный deploy:

1. остановить producer, чтобы не приходили новые события;
2. дождаться WAL quiescence на старом master;
3. остановить все PG writers;
4. записать final LSN;
5. дождаться, пока standby replay догонит LSN;
6. остановить старый Compose PostgreSQL;
7. выполнить `pg_promote` на `az-db`;
8. проверить `pg_is_in_recovery() = false`, timeline и smoke marker;
9. переключить clients на новый overlay endpoint;
10. пересоздать app containers и проверить readiness;
11. запустить producer и убедиться, что row count растёт на новом primary;
12. только после acceptance window решать судьбу старого container/volume.

Текущий playbook удаляет старый container/volume в финале и не реализует failback.
Перед демо нужны rehearsal, backup, explicit approval и сохранённый путь возврата.
Нельзя считать promotion успешным только по `pg_promote`: нужны LSN, client
repoint и end-to-end write proof.

### Stage 12 — observability and final smoke

После каждого state-changing batch оператор фиксирует:

| Этап | Минимальная проверка |
|---|---|
| Azure preflight | safe context/quota/name result без IDs |
| Backend | Entra auth, container, versioning/soft delete, RBAC |
| Image | gallery definition/version/replication |
| Terraform | fmt/validate и ожидаемый add-only plan |
| Inventory | ровно пять узлов, groups, LUN/mount map |
| Ansible | failed=0, no critical skips, idempotent rerun |
| WireGuard | четыре peers/узел и свежие handshakes |
| Storage | LVM/RAID/mount/ownership и backup path |
| Stateful | service readiness, bind/auth и read-only probes |
| Compose | rendered config, health/readiness и resource limits |
| App | domain E2E, idempotency, metrics, failure semantics |
| Replication | streaming, LSN lag, standby read-only |
| Cutover | primary state, client repoint, new writes, rollback artifact |
| Monitoring | targets up, Aegis dashboard, test alert |
| Teardown/rollback | PlanOnly scope, protected backend, restore evidence |

Сейчас эта таблица — acceptance checklist. Ни один runtime result не был создан в
этом этапе 0.

## 7. PostgreSQL replication: что объяснить на вопрос «зачем?»

Replication даёт возможность подготовить native PG на `az-db` без немедленного
переключения клиентов. Старый local PG продолжает принимать writes, а standby
получает WAL. Это уменьшает cutover downtime, но не превращает систему в
автоматическую HA: synchronous durability, quorum, fencing и failback отсутствуют.

Критические invariants:

- standby не принимает INSERT;
- replay LSN не отстаёт от final master LSN перед promote;
- после promote старый master выключен, чтобы не возник split-brain;
- clients используют новый endpoint и один declared primary;
- новая запись видна на native PG после repoint;
- old volume не удаляется до acceptance/backup gate.

## 8. Основные риски и ответы на них

| Риск | Почему важен | Как говорить на демо |
|---|---|---|
| Backend legacy/занятое имя | Terraform не сможет безопасно инициализироваться в новой подписке | «Backend — отдельный readiness blocker; Entra-only bootstrap должен завершиться до Terraform» |
| Packer RG/location conflict | Terraform может попытаться заменить RG с gallery | «Сначала разделяем image и workload ownership либо выравниваем location; import не считаем автоматизацией» |
| Regional quota | Capacity считается по регионам, а не одной общей цифрой | «Проверяем SKU и обе quota в каждом регионе read-only» |
| Широкий NSG | Management ports и internal protocols превышают Zero-Trust policy | «SSOT ports и HCL сейчас расходятся; это блокер до apply» |
| WireGuard peer gap | Пропущенный peer ломает east-west path | «Нужен fail-fast на четыре peers и fresh handshake evidence» |
| Local/native duplicate stateful | Сервисы могут писать не туда, куда ожидает владелец | «Текущий flow гибридный; cutover — отдельная операция с LSN proof» |
| Single-node Kafka/etcd | Нет automatic HA | «Это capstone compromise, failure behavior и scope явно оговорены» |
| Tracked credentials | Credential leakage invalidates security story | «До rollout credentials удаляются, вводится Vault/secret scan/rotation» |
| Incomplete ledger | Одна строка debit/credit не доказывает balanced double-entry | «Текущий endpoint — smoke prototype; invariant входит в следующий acceptance gate» |
| No Nginx config | Public app path не соответствует архитектуре | «Ingress пока not ready; direct app ports не называются production surface» |
| No CI/rollback | Повторный deploy и возврат версии не воспроизводимы | «Сначала release manifest, PlanOnly и rollback rehearsal» |
| RAID ≠ backup | RAID переживает диск, но не operator/data-region loss | «Нужны WAL-G/offsite copy и restore test» |

## 9. Вопросы владельцу проекта и короткие ответы

| Вопрос | Короткий честный ответ |
|---|---|
| Что готово прямо сейчас? | IaC-каркас и несколько FastAPI/Compose/Ansible срезов; полный runtime rollout не подтверждён. |
| Почему пять VM? | Изоляция ingress, DB, messaging, coordination и backup/DR плюс демонстрация multi-region trade-offs. |
| Почему базы не в Kubernetes? | ADR-0001: predictable I/O, kernel tuning и прямой block storage важнее удобства scheduler на этом этапе. |
| Зачем WireGuard поверх VNet? | VNet даёт underlay, WG добавляет cryptographic node identity и overlay-only service access. |
| Kafka — KRaft или ZooKeeper? | Native VM — KRaft; local Compose — ZooKeeper. Это documentation/runtime drift, который нужно устранить. |
| Где используется etcd? | В target design — locks/election; текущий app flow его не использует, native config ещё localhost-only. |
| Ledger уже double-entry? | Нет. Прототип хранит debit/credit-поля в одной записи; balanced journal constraints — readiness gap. |
| Как работает idempotency? | Ledger использует unique `(tenant_id, external_ref)`, tx-writer — transaction UUID; matcher требует атомарного GET/consume улучшения. |
| Что будет при ошибке normalizer? | Сейчас downstream exception логируется, но endpoint может вернуть accepted; это известный correctness blocker. |
| Что доказывает replication? | Streaming/LSN/read-only checks докажут transport и catch-up, но один standby не даёт automatic HA. |
| Как избежать split-brain при promote? | Quiesce writes, stop old master, wait final LSN, promote только один primary и подтвердить client repoint. |
| Можно ли сразу удалить старый PG volume? | Нет. Только после backup, acceptance window и доказанного rollback/failback. |
| Где secret management? | Часть PG vars — Ansible Vault, но tracked Compose credential остаётся blocker; rollout должен быть остановлен до очистки. |
| Есть CI/CD? | Нет; EP-003 открыт, текущий deploy — отдельная Ansible/manual path. |
| Что показывает Grafana? | Сейчас в основном host metrics; app pipeline dashboard и alert coverage ещё не закрыты. |
| Что случится при падении Kafka/etcd? | HA не обещана; нужно показать documented failure behavior, а не скрывать single-node compromise. |
| Как откатить приложение? | Нужны immutable tags/digests и release manifest; `docker compose down` сам по себе rollback не является. |
| Как откатить state? | Remote backend versioning/backup и отдельный DB restore/failback procedure; это не обычный code rollback. |
| Можно ли сейчас делать destroy? | Нет: до стоп-фразы запрещены mutations, а текущему teardown не хватает PlanOnly/scope guards. |
| Как выглядит успешный demo gate? | Каждый stage имеет redacted evidence, add-only plan, working smoke/E2E, monitoring signal и проверенный rollback path. |

## 10. Финальная формулировка для демонстрации

«Aegis показывает, как B2B reconciliation может перейти от feed к audit-able
ledger и discrepancy signal через изолированные tiers, event backbone и
Zero-Trust overlay. Сегодня мы честно отделяем работающий prototype flow от
следующих readiness gates: переносимый Entra backend, согласованный Packer/Terraform
bootstrap, least-privilege network, stateful cutover, secret hygiene, Nginx,
tests, monitoring и rollback. Каждый gate имеет измеримый критерий, поэтому
демонстрация показывает не только happy path, но и инженерные ограничения.»
