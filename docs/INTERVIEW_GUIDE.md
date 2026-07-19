---
title: Aegis Interview Guide
status: stable
audience: [candidate, interviewers, reviewers]
last_verified: 2026-07-19
related:
  - ../README.md
  - ../ARCHITECTURE.md
  - PROJECT_WALKTHROUGH.md
  - PRESENTATION.md
  - DEPLOYMENT_READINESS.md
  - KNOWN_LIMITATIONS.md
  - ../CONTRIBUTORS.md
---

# Aegis Interview Guide

Этот документ помогает представить Aegis на собеседовании без преувеличений:
от короткого elevator pitch до технического разбора архитектуры, решений,
ограничений и личного вклада.

## 1. Главное правило ответа

Aegis — командный учебный capstone-проект. Авторство исходных изменений
сохраняется в Git history.

Моя подтверждённая зона ответственности:

- анализ deployment readiness;
- безопасная PowerShell-оркестрация;
- verification flow и эксплуатационные проверки;
- operational documentation и runbooks;
- security review и public-release hardening;
- подготовка репозитория и релиза к публичной демонстрации.

На собеседовании нужно разделять:

1. **Что реализовано и проверено.**
2. **Что реализовано частично.**
3. **Что является целевой архитектурой.**
4. **Что сделано лично мной, а что — командой.**

## 2. Рассказ за 60 секунд

> Aegis — командный DevOps capstone, в котором мы построили и проверили
> multi-region инфраструктуру в Microsoft Azure. Платформа состоит из пяти Linux
> VM в трёх регионах. Packer формирует базовый образ, Terraform управляет
> облачными ресурсами и remote state, Ansible конфигурирует ОС, сеть, диски и
> сервисы, а PowerShell-оркестратор связывает этапы в безопасный deployment flow.
> Между узлами работает WireGuard full mesh, используются PostgreSQL streaming
> replication, Kafka KRaft, VictoriaMetrics и Grafana. Моя зона ответственности —
> deployment readiness, безопасная оркестрация с checkpoints и подтверждениями,
> verification flow, эксплуатационная документация, security review и подготовка
> публичного релиза. Я не называю проект production-ready: single-node Kafka и
> etcd, отсутствие полноценного HA, mTLS и проверенного DR явно зафиксированы как
> ограничения.

## 3. Рассказ на 5 минут

### 0:00–0:40 — задача

Aegis моделирует B2B reconciliation-платформу. Внешние финансовые данные могут
отличаться форматом, timezone, rounding, комиссиями и external reference.
Платформа должна принимать события, нормализовать их, сохранять audit trail,
проводить ledger-операции, находить расхождения и поддерживать восстановление.

Главная цель capstone — показать не только приложение, а полный путь доставки
инфраструктуры: image, cloud resources, configuration, deployment, verification
и rollback documentation.

### 0:40–1:40 — архитектура

Развёрнуто пять VM:

| Узел | Регион | Назначение |
|---|---|---|
| `az-app` | `australiaeast` | Nginx, FastAPI services, Compose profile, Grafana, VictoriaMetrics |
| `az-db` | `australiaeast` | PostgreSQL, MongoDB, Redis |
| `az-kafka` | `australiasoutheast` | Kafka в KRaft mode |
| `az-etcd` | `australiasoutheast` | etcd demonstration node |
| `az-storage` | `eastasia` | RAID5 storage и backup target |

Только `az-app` имеет public IP. Доступ к private nodes выполняется через
SSH ProxyJump. Межсервисный transport идёт по WireGuard overlay
`10.100.0.0/24`, построенному поверх Azure VNet peering.

### 1:40–2:40 — delivery flow

1. Packer определяет повторяемый Ubuntu image.
2. Terraform создаёт Azure resource graph и generated inventory.
3. Ansible конфигурирует ОС, диски, WireGuard, stateful services,
   observability и application runtime.
4. PowerShell управляет стадиями и safety gates.
5. Verify выполняет read-only acceptance checks.
6. Финальный Terraform plan подтверждает отсутствие drift.

CI выполняет только non-destructive проверки и не получает Azure credentials.

### 2:40–3:40 — безопасность и управляемость

Оркестратор использует:

- explicit confirmation перед deployment;
- сохранённый Terraform plan;
- блокировку неожиданных delete/replace actions;
- prerequisite и dirty-tree gates;
- stage checkpoints и resume;
- redacted logs;
- отдельный Destroy flow;
- read-only Verify и Status.

Secrets, backend coordinates, state files и runtime credentials не публикуются.

### 3:40–4:30 — доказательства

В проверенной демонстрации подтверждены:

- пять VM в трёх регионах;
- successful SSH readiness;
- Ansible `failed=0`, `unreachable=0`;
- WireGuard full mesh;
- RAID5 mount;
- Node Exporter, VictoriaMetrics и Grafana;
- десять Compose services;
- restricted Nginx health surface;
- финальный Terraform plan без изменений.

### 4:30–5:00 — ограничения

Проект не заявляет production HA. Открытые gaps:

- single-node Kafka;
- single-node etcd;
- нет автоматического PostgreSQL failover с fencing и rejoin;
- не доказаны offsite immutable backup и restore rehearsal;
- не измерены RPO/RTO;
- отсутствуют service mTLS, external secret manager и полноценные SLO.

Это не слабость презентации, а показатель инженерной честности.

## 4. Углублённый рассказ на 10–15 минут

После пятиминутной версии раскрыть следующие темы.

### 4.1 Почему пять VM

Разные роли имеют разные I/O profiles, blast radius и жизненный цикл.
Database, messaging, coordination, storage и ingress не объединены в одну VM,
чтобы продемонстрировать ответственность tiers и failure domains.

Это не означает, что пять VM автоматически дают HA. Разделение ролей уменьшает
связность, но Kafka и etcd остаются single-node.

### 4.2 Почему три региона

Multi-region placement демонстрирует:

- региональные failure domains;
- latency и egress trade-offs;
- network topology;
- отдельный storage/DR tier;
- необходимость учитывать regional SKU и quota.

Три региона не равны готовому disaster recovery. DR требует backup,
restore rehearsal, measured RPO/RTO и documented failover procedure.

### 4.3 Почему WireGuard поверх VNet peering

VNet peering даёт underlay connectivity. WireGuard добавляет encrypted overlay,
deterministic service addresses и дополнительную host-level boundary.

WireGuard не заменяет:

- application authentication;
- authorization;
- service identity;
- mTLS;
- secret rotation;
- network policy;
- high availability.

### 4.4 Почему Packer, Terraform и Ansible разделены

| Инструмент | Ответственность |
|---|---|
| Packer | Повторяемый базовый образ |
| Terraform | Azure resource lifecycle и generated connection artifacts |
| Ansible | Конфигурация ОС, storage, network и runtime |
| PowerShell | Оркестрация, gates, checkpoints и verification |

Это разделяет immutable base, cloud lifecycle, host configuration и operator
workflow. Инструменты не должны дублировать владение одним ресурсом.

### 4.5 Remote Terraform state

Backend отделён от основной инфраструктуры, чтобы переживать teardown.
Доступ выполняется через Microsoft Entra ID и RBAC без storage account keys.
Конкретные backend coordinates хранятся в локальном gitignored
`terraform/backend.hcl`.

### 4.6 Текущий application path

Текущий runtime является гибридным:

- часть сервисов использует local Compose dependencies на `az-app`;
- `producer` и `tx-writer` используют remote Kafka через WireGuard;
- PostgreSQL replication/cutover automation представляет resilience workstream;
- native databases на `az-db` не следует выдавать за полностью подключённый
  production data path.

### 4.7 PostgreSQL replication и cutover

Репозиторий содержит playbooks для:

- replication setup;
- replication verification;
- promotion;
- post-promotion checks;
- application repointing.

Но automated failover, split-brain prevention, fencing, rejoin и measured data
loss не доказаны. Поэтому корректная формулировка — controlled replication and
cutover workflow, а не production HA cluster.

### 4.8 Observability

VictoriaMetrics собирает metrics, Grafana визуализирует состояние, Node Exporter
даёт host-level telemetry.

Для production-направления нужны:

- actionable alerts;
- SLO и error budgets;
- centralized logs;
- distributed tracing;
- retention и capacity policy;
- проверенные incident runbooks.

## 5. Мой личный вклад

### 5.1 Deployment readiness

Я анализировал готовность проекта к повторяемой демонстрационной раскатке:

- prerequisites;
- cloud quotas и regional constraints;
- backend readiness;
- repository safety;
- stage dependencies;
- acceptance evidence;
- blockers и limitations.

### 5.2 Безопасная PowerShell-оркестрация

Я подготовил guarded workflow вокруг Packer, Terraform и Ansible:

- действия Preflight, Plan, Deploy, Verify, Status и Destroy;
- explicit deployment confirmation;
- saved Terraform plan;
- delete/replace blocking;
- checkpoints и resume;
- разделение Deploy и Destroy;
- redacted logs;
- deployment summary;
- WSL2/Ansible integration.

### 5.3 Verification и operations

Я участвовал в создании:

- read-only verification flow;
- operational runbooks;
- troubleshooting и rollback guidance;
- deployment evidence;
- current-versus-target documentation;
- presentation and interview materials.

### 5.4 Public-release hardening

Перед публикацией я выполнил:

- secret hygiene и Gitleaks scanning;
- исключение state, backend, credentials и local artifacts;
- repository validation;
- Terraform validation без backend connection;
- CI и Dependabot setup;
- documentation hardening;
- отдельный portfolio remote;
- public release `v1.0.0`.

### 5.5 Что не нужно приписывать себе

Не следует говорить:

- «Я один разработал весь Aegis».
- «Я написал каждый Terraform module и Ansible role».
- «Это production-ready HA-платформа».
- «Все databases уже используются приложением удалённо».
- «DR доказан».
- «Kubernetes реализован в текущей версии».

Корректная формулировка:

> Проект командный. Мой основной вклад — readiness, orchestration,
> verification, operations, security review и public-release hardening.
> Авторство отдельных компонентов подтверждается Git history.

## 6. Ключевые инженерные решения

### Почему VM, а не Kubernetes

В capstone stateful tiers оставлены на VM, чтобы глубже проработать Linux,
storage, networking, PostgreSQL и service lifecycle без маскировки деталей
managed orchestration.

Целевое развитие предусматривает Kubernetes для ingress и stateless workloads,
но databases не должны переноситься туда только ради слова Kubernetes.

### Почему hybrid Compose profile

Compose позволил получить воспроизводимый application slice и проверить
delivery flow, пока native remote stateful integration остаётся отдельным
workstream.

Недостаток — часть data path локальна для `az-app`, поэтому такой профиль нельзя
выдавать за полностью distributed production architecture.

### Почему checkpoints

Долгий cloud deployment может завершиться между стадиями. Checkpoints позволяют
возобновить процесс с известной точки и не повторять успешно завершённые
операции без необходимости.

Checkpoint не заменяет idempotency. Каждая стадия всё равно должна безопасно
проверять текущее состояние.

### Почему отдельный Destroy

Deployment и destruction имеют разный risk profile. Отдельный entry point и
confirmation уменьшают вероятность случайного удаления инфраструктуры.

### Почему CI non-destructive

CI проверяет code quality и security без доступа к cloud credentials. Это
уменьшает blast radius публичного репозитория и не создаёт расходы при каждом PR.

## 7. Частые вопросы интервьюера

### 1. Что произойдёт при отказе `az-app`?

Публичный ingress и текущие application services станут недоступны. В текущей
версии нет redundant ingress или workload replicas. Целевое решение —
Kubernetes или несколько stateless nodes за load balancer.

### 2. Что произойдёт при отказе Kafka?

Single broker означает остановку event path. Для production нужны минимум три
brokers, replication factor, `min.insync.replicas`, authentication, TLS,
capacity monitoring и tested recovery.

### 3. Почему etcd single-node?

Это демонстрационный coordination tier. Single-node etcd не даёт consensus HA.
В production нужен нечётный кластер минимум из трёх members либо удаление etcd,
если use case не оправдывает отдельную систему.

### 4. RAID5 — это backup?

Нет. RAID повышает доступность при отказе диска, но не защищает от удаления,
corruption, compromise или потери региона. Нужны versioned immutable offsite
backups и регулярные restore tests.

### 5. Как защищён SSH?

Public SSH разрешён только для operator IP на ingress node. Private nodes
доступны через ProxyJump. Дополнительно используются NSG, UFW и host hardening.

### 6. Почему только `az-app` имеет public IP?

Это уменьшает внешнюю поверхность. Databases, messaging и storage не должны
быть доступны напрямую из Internet.

### 7. Что хранится в Terraform state?

Resource identifiers, attributes и потенциально чувствительные значения.
Поэтому state хранится удалённо, защищается RBAC и не публикуется в Git.

### 8. Как предотвращается случайный destroy?

Отдельный Destroy action, явное подтверждение, branch/tree checks, планирование
и отсутствие автоматических destructive CI jobs.

### 9. Что делает `terraform plan` перед deploy?

Формирует ожидаемый change set. Оркестратор сохраняет plan и проверяет
неожиданные delete/replace operations до apply.

### 10. Что означает финальный `No changes`?

После deployment фактическое состояние соответствует Terraform configuration
на момент проверки. Это не доказывает отсутствие будущего drift.

### 11. Как работает resume?

После успешной стадии сохраняется checkpoint. Повторный запуск сверяет контекст
и продолжает с незавершённого этапа.

### 12. Как управляются secrets?

Secrets не хранятся в Git. В публичной версии используются external injection,
local ignored files и redaction. Целевое решение — Azure Key Vault или другой
external secret manager с rotation.

### 13. Почему Entra ID для backend?

Чтобы не использовать storage access keys и применять identity-based access с
RBAC и auditability.

### 14. Как проверяется Ansible?

CI выполняет syntax checks на fixture inventory. Runtime correctness
подтверждается отдельной deployment verification, потому что syntax check не
заменяет выполнение на hosts.

### 15. Что проверяет Gitleaks?

Git history и repository content на известные patterns секретов. Он снижает
риск, но не доказывает отсутствие всех чувствительных данных, поэтому дополняет,
а не заменяет manual review.

### 16. Где observability gaps?

Нет полного alerting, SLO, centralized logs, traces и capacity baselines.
Metrics stack реализован, но production observability lifecycle ещё не закрыт.

### 17. Какой RPO/RTO?

В текущей версии они не измерены, поэтому нельзя называть числа. Для ответа
нужны controlled failure tests, backup/restore rehearsal и measured timelines.

### 18. Что бы вы улучшили первым?

1. External secret management и service TLS.
2. Redundant ingress/stateless workloads.
3. Multi-node Kafka.
4. PostgreSQL failover with fencing/rejoin.
5. Immutable offsite backup и restore tests.
6. Alerts, SLO, logs и tracing.
7. Policy as code и cost controls.

### 19. Как снизить стоимость?

- right-sizing;
- shutdown schedules для lab environments;
- spot instances там, где допустимо;
- regional consolidation для non-DR environments;
- storage lifecycle policy;
- cost budgets и alerts;
- уничтожение временных environments после demo.

### 20. Почему проект полезен для DevOps-роли?

Он показывает полный инженерный цикл: IaC, image lifecycle, configuration
management, networking, stateful systems, observability, security gates,
deployment operations, documentation и честную оценку production gaps.

## 8. Сценарий демонстрации репозитория

Рекомендуемый порядок показа:

1. `README.md` — цель, verified state и общий delivery flow.
2. `ARCHITECTURE.md` — topology, current/target split и boundaries.
3. `scripts/aegis.ps1` — operator interface и safety gates.
4. `.github/workflows/quality.yml` — non-destructive CI.
5. `.github/workflows/security.yml` — Gitleaks.
6. `docs/DEPLOYMENT_READINESS.md` — evidence и blockers.
7. `docs/KNOWN_LIMITATIONS.md` — инженерная честность.
8. `docs/adr/` — обоснование решений.
9. GitHub Pull Requests — dependency updates и зелёные checks.
10. Release `v1.0.0` — стабильная публичная точка проекта.

Не нужно начинать с большого листинга Terraform. Сначала показать систему,
границы и delivery workflow, затем открыть код по вопросу интервьюера.

## 9. Формулировки для резюме

### Вариант 1 — компактный

- Подготовил безопасный deployment workflow multi-region Azure-платформы:
  Terraform, Packer, Ansible, PowerShell checkpoints, verification и rollback
  documentation.

### Вариант 2 — технический

- Реализовал guarded PowerShell-оркестрацию для пяти Azure VM в трёх регионах:
  saved Terraform plan, delete/replace gates, WSL2/Ansible integration,
  checkpoints/resume, redacted logs и read-only acceptance checks.

### Вариант 3 — reliability/security

- Провёл deployment-readiness и security hardening командного DevOps capstone:
  remote state через Entra ID, secret hygiene, Gitleaks, non-destructive GitHub
  Actions, operational runbooks и публичный release workflow.

### Вариант 4 — полный

- Участвовал в создании и проверке multi-region Azure infrastructure platform с
  WireGuard full mesh, PostgreSQL replication, Kafka KRaft,
  VictoriaMetrics/Grafana и automated delivery через Packer, Terraform и
  Ansible; отвечал за orchestration, verification, operations и public release.

## 10. STAR-история

### Situation

Командный capstone содержал много инфраструктурных компонентов, но не имел
единого безопасного пути повторяемой демонстрационной раскатки и ясного
разделения current state, target state и неподтверждённых claims.

### Task

Подготовить проект к управляемому deployment, проверке, публичной публикации и
технической защите без утечки credentials и без destructive automation.

### Action

- провёл readiness audit;
- зафиксировал gates и blockers;
- подготовил PowerShell orchestration;
- добавил checkpoints, confirmations и redaction;
- оформил Verify/Status;
- усилил CI и secret scanning;
- переработал architecture/operations documentation;
- выполнил public-release hardening и выпустил `v1.0.0`.

### Result

Получен публичный репозиторий с зелёными Quality/Security checks,
воспроизводимым operator workflow, доказательствами verified deployment,
зафиксированными limitations, ADR и стабильным release.

## 11. Финальный checklist перед собеседованием

- Я могу объяснить Aegis за 60 секунд.
- Я могу нарисовать пять nodes и три региона без подсказки.
- Я различаю underlay VNet peering и WireGuard overlay.
- Я объясняю границы Packer, Terraform, Ansible и PowerShell.
- Я не называю single-node Kafka/etcd отказоустойчивыми.
- Я не называю RAID backup.
- Я не придумываю RPO/RTO.
- Я честно называю проект командным.
- Я могу показать личный вклад через files и Git history.
- Я начинаю demo с архитектуры и delivery flow, а не с листинга кода.
- Я знаю три главных improvement: secrets/TLS, HA, tested DR.
- Я могу объяснить, почему CI не выполняет cloud mutations.
