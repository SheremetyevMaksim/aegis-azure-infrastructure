---
title: Топология сети (SSOT)
status: stable
audience: [ops, llm, reviewers]
last_verified: 2026-07-18
related:
  - terraform/azure.tf
  - ansible/roles/05-overlay-network/
  - docs/adr/0003-multi-region-topology.md
  - docs/adr/0004-wireguard-mesh-zero-trust.md
---

# Топология сети

> SSOT для всего, что касается «какие IP, какие подсети, что с чем связано». Если в коде/доках встречается противоречие — правда здесь.

## 1. Адресное пространство

| Уровень | CIDR | Где живёт |
|---|---|---|
| VNet r1 (australiaeast) | `10.10.0.0/16` | `azurerm_virtual_network.v1` |
| └─ Subnet s1 | `10.10.1.0/24` | `azurerm_subnet.s1` |
| VNet r2 (australiasoutheast) | `10.11.0.0/16` | `azurerm_virtual_network.v2` |
| └─ Subnet s2 | `10.11.1.0/24` | `azurerm_subnet.s2` |
| VNet r3 (eastasia) | `10.12.0.0/16` | `azurerm_virtual_network.v3` |
| └─ Subnet s3 | `10.12.1.0/24` | `azurerm_subnet.s3` |
| WireGuard overlay | `10.100.0.0/24` | плоскость управления (Ansible role `05-overlay-network`) |

**Принцип нейминга:** `10.1X.0.0/16` где `X` = номер региона. Просто и читается с первого взгляда.

## 2. Узлы

| Узел | Регион | VNet/Subnet | Public IP | Private IP (пример) | Overlay IP |
|---|---|---|---|---|---|
| `az-app` | r1 | s1 | dynamic (см. `terraform output`) | dynamic | `10.100.0.10` |
| `az-db` | r1 | s1 | — | dynamic | `10.100.0.11` |
| `az-kafka` | r2 | s2 | — | dynamic | `10.100.0.12` |
| `az-etcd` | r2 | s2 | — | dynamic | `10.100.0.13` |
| `az-storage` | r3 | s3 | — | dynamic | `10.100.0.14` |

**Источник реальных IP:** `terraform output` или `terraform/.generated/ssh_config`.

**Overlay IP** генерируется детерминированно: `10.100.0.{index in groups['azure_nodes'] + 10}`. Изменение порядка узлов в inventory **переназначит overlay IP** — менять с осторожностью.

## 3. Peering между VNet

```mermaid
graph LR
  V1["aegis-demo-r1-network-vnet<br/>10.10.0.0/16"] <-->|p12 / p21| V2["vnet-r2 (legacy)<br/>10.11.0.0/16"]
  V1 <-->|p13 / p31| V3["aegis-demo-r3-storage-vnet<br/>10.12.0.0/16"]
  V2 <-->|p23 / p32| V3
```

**Full Mesh:** Все регионы соединены напрямую. Пакеты идут кратчайшим путем.

> **✅ Архитектурное решение реализовано:** см. [ADR-0006](adr/0006-r2-r3-peering.md).

## 4. NSG (security groups)

| NSG | Применяется к | Inbound rules |
|---|---|---|
| `nsg1` | NIC `az-app` | SSH/Grafana от `var.operator_ip`, HTTP demo ingress и зарезервированный 443 из Internet, WireGuard UDP 51820 из VNet CIDR |
| `nsg-r1` | NIC `az-db` | SSH и WireGuard UDP 51820 только из VNet CIDR |
| `nsg-r2` | NIC `az-kafka`, `az-etcd` | SSH и WireGuard UDP 51820 только из VNet CIDR |
| `nsg-r3` | NIC `az-storage` | SSH и WireGuard UDP 51820 только из VNet CIDR |

> NSG назначаются на NIC, а не на общие подсети: приложение и БД используют одну подсеть r1, но получают разные поверхности доступа. Сервисные порты не публикуются в Azure NSG; межсервисный доступ контролируется WireGuard и UFW.

## 5. Public-facing surface

Только `az-app` имеет public IP. Доступы:
- **22/tcp** — SSH с `var.operator_ip` (whitelist).
- **80/tcp** — HTTP demo ingress (Nginx, только read-only health/readiness).
- **443/tcp** — разрешён NSG, но TLS listener пока не развёрнут.
- **51820/udp** — WireGuard endpoint (для пиров из других VNet).

Все остальные узлы достижимы только:
- через ProxyJump `az-app` (для SSH);
- через VNet peering (для L3 внутри Azure);
- через WG overlay (для приложений).

## 6. WireGuard mesh

Реализация — Ansible role `05-overlay-network`. Принцип:
- Каждый узел получает свой keypair (`/etc/wireguard/{privatekey,publickey}`).
- `wg0.conf` рендерится из шаблона `wg0.conf.j2` — для каждого пира одна `[Peer]` секция.
- `Endpoint` = `ansible_host` пира (т.е. реальный приватный или публичный IP в VNet).
- `AllowedIPs` = overlay IP пира (`10.100.0.X/32`).
- `PersistentKeepalive = 25` — держит NAT-туннель для приватных пиров.

Все приложения (PG, Mongo, Kafka, etcd, ...) **слушают на overlay IP**, не на VNet IP. Это даёт Zero-Trust по-умолчанию: даже если кто-то получил VNet-доступ, он не достучится до сервиса без WG-ключа.

## 7. Изменения, которые перерисовывают эту страницу

При следующих действиях обнови этот файл и `last_verified`:
- Добавление/удаление узла.
- Изменение CIDR.
- Добавление/удаление peering.
- Смена принципа выдачи overlay IP.
