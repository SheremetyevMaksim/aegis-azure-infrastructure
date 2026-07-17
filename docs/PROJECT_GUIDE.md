# Aegis Project Guide

## Назначение
Aegis демонстрирует защищённый поток финансового события: приём, запись,
нормализация, сопоставление и наблюдаемость.

## Архитектура и данные
Пять VM: `az-app` (ingress/приложение), `az-db` (PostgreSQL/Mongo/Redis),
`az-kafka`, `az-etcd`, `az-storage`. Узлы распределены по трём регионам и
соединяются VNet peering и WireGuard. Запрос проходит через Nginx → API → Kafka
→ normalizer/ledger → matcher; метрики поступают в monitoring.

Packer создаёт golden image, Terraform описывает Azure, Ansible конфигурирует
узлы, Compose служит локальным профилем и не является доказательством remote
deployment.

## Current и target
Current — прототип с гибридными stateful-компонентами и неполным E2E. Target —
единый overlay-поток, внешние секреты, идемпотентный orchestrator и проверяемый
rollback. SPOF: single Kafka, single etcd, один app ingress и незавершённая
репликация PostgreSQL. HA и runtime evidence пока не подтверждены.
