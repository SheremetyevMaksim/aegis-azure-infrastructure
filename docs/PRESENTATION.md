# Presentation

## 5 минут
0:00 business goal; 1:00 architecture; 2:00 request/data path; 3:30 safety
gates; 4:30 current vs target and limitations.

## 10 минут
Добавить Packer/Terraform/Ansible flow, backend Entra auth, WireGuard, NSG,
checkpoints и Verify evidence.

## 15 минут
Добавить PostgreSQL replication/cutover, failure modes, rollback design,
quota/SKU and secret policy; live deployment remains conditional.

## Вопросы аудитории
1. Зачем пять VM? — Разделение ролей и failure domains.
2. Почему три региона? — Демонстрация placement и resilience trade-off.
3. Где state? — Entra-only Blob backend.
4. Почему Packer? — Повторяемый immutable base image.
5. Что делает Terraform? — Azure resource graph.
6. Что делает Ansible? — Host/runtime configuration.
7. Compose remote? — Нет, это local profile.
8. Главный SPOF? — Single Kafka/etcd.
9. Как защищён SSH? — `operator_ip` only.
10. Public ports? — Только 80/443 ingress.
11. Что такое WireGuard? — Overlay control/data path.
12. Почему Entra auth? — Без storage access keys.
13. Как resume? — Stage checkpoints.
14. Как остановить Deploy? — First error and explicit gate.
15. Как rollback? — Release/image/data procedures, not Destroy.
16. Что доказано локально? — Syntax, format, validate and parser checks.
17. Что требует deployment? — Quotas, runtime health and replication.
18. Есть ли HA? — Нет, не утверждается без evidence.
19. Где secrets? — Vault/external injection, never in Git.
20. Что покажет demo? — Honest prototype plus readiness gates.
