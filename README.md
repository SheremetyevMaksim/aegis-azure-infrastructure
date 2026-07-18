# 🛡️ Project Aegis: B2B Reconciliation & Ledger Platform.

> **Статус:** Phase 0 (Infrastructure & Hygiene) завершена. Переходим к Phase 1 (Прототип приложения).

Aegis — это B2B SaaS-платформа для fintech-компаний, предназначенная для нормализации транзакционных потоков, мэтчинга и ведения двойной записи (Double-entry Ledger). Подробное бизнес-обоснование и план развития описаны в [План продукта (PROJECT_PLAN.md)](docs/PROJECT_PLAN.md).

Этот репозиторий содержит **полностью автоматизированную инфраструктуру** для работы платформы, реализующую паттерны Enterprise-уровня.

---

## 🏗 Архитектура Инфраструктуры

Мы используем гибридный подход: Ingress и Stateless сервисы работают в песочницах (future Kubernetes), а Stateful-слой (Базы данных и Message Brokers) вынесен на классическое ВМ-развертывание со строгой изоляцией дисковой подсистемы (LVM/RAID) и глубоким тюнингом ядра (BBR, THP, Page Cache).

- **Multi-Region:** Инфраструктура развернута в 3 регионах Azure.
- **Zero-Trust Mesh:** Все 5 узлов общаются исключительно через зашифрованный **WireGuard** оверлей (`10.100.0.0/24`). Никакие порты баз данных не "смотрят" даже во внутреннюю VNet сеть.
- **Observability:** VictoriaMetrics и Grafana развернуты из коробки для сбора системных метрик (`node_exporter`).

> 📚 **Техническая документация (SSOT)**
> - [Топология и IP-адресация](docs/topology.md)
> - [Каталог открытых портов](docs/ports.md)
> - [Архитектурные решения (ADR)](docs/adr/README.md)

---

## 🚀 Быстрый старт (Deployment)

Вся инфраструктура полностью управляется через IaC (Terraform + Ansible). Ручные операции запрещены.

### 0. Закреплённый базовый образ (Packer)
Мы используем "золотой образ" для четырёх основных VM. Storage tier в eastasia
использует Gen2 marketplace image с Ansible bootstrap, поскольку защищённая
Gallery version не реплицирована в новый r3; см. [ADR-0008](docs/adr/0008-storage-tier-eastasia.md).

В существующем окружении `packer build` не выполнять: проверенная Gallery version
закреплена в `terraform/image.auto.tfvars`, чтобы новая timestamp-version не
вызвала replacement четырёх работающих VM. В новой подписке Entra-only backend,
Gallery и pinned image создаются отдельным явно одобренным prerequisite-процессом;
Deploy только проверяет их read-only и не выполняет bootstrap/build/import.

### 1. Поднятие облачных ресурсов (Terraform)
Оркестратор создаёт saved plan, блокирует неожиданные delete/replacement и
выполняет Terraform → SSH readiness → Ansible → Application → Verify.
```powershell
.\scripts\aegis.ps1 -Action Deploy -ConfirmDeployment
```

### 2. Повторная read-only проверка
Deploy уже выполняет конфигурацию узлов, Application и Verify. Повторить только
приёмочные проверки без изменения инфраструктуры можно командой:

```powershell
.\scripts\aegis.ps1 -Action Verify
```

---

## 🔑 Доступ к серверам (Bastion SSH)

Публичный IP есть только у `az-app`. Terraform генерирует bastion/ProxyJump
конфигурацию, поэтому динамические IP не нужно копировать в документацию:

```bash
ssh -F terraform/.generated/ssh_config az-app
ssh -F terraform/.generated/ssh_config az-db
ssh -F terraform/.generated/ssh_config az-kafka
ssh -F terraform/.generated/ssh_config az-etcd
ssh -F terraform/.generated/ssh_config az-storage
```

> **Проверенные demo endpoints:**
> - **Aegis API health:** `http://<app-public-ip>/ledger/health`
> - **Grafana:** `http://<app-public-ip>:3000` (доступ ограничен `operator_ip`)
>
> Прямые порты приложений `8081–8085` привязаны к loopback. Публичный Nginx
> пропускает только read-only `/ledger/health` и `/ledger/ready`; TLS остаётся
> отдельным hardening-этапом.
# Documentation

- [Project Guide](docs/PROJECT_GUIDE.md)
- [Deployment Guide](docs/DEPLOYMENT_GUIDE.md)
- [Demo Runbook](docs/DEMO_RUNBOOK.md)
- [Presentation](docs/PRESENTATION.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Quick Reference](docs/QUICK_REFERENCE.md)
- [Rollback and Destroy](docs/ROLLBACK_AND_DESTROY.md)
