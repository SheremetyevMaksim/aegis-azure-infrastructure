# Troubleshooting

- Terraform Registry DNS: retry offline init when DNS is restored; do not use apply.
- Missing backend: create it only through approved Entra bootstrap; never use keys.
- Missing image: verify gallery/image version read-only and stop.
- Quota/SKU: check regional SKU/usage and reduce scope; do not mutate quota.
- Azure login: re-authenticate with `az login`; do not print account identifiers.
- WSL world-writable: set explicit `ANSIBLE_CONFIG` and run from repo root.
- Ansible Vault: provide operator password through approved local mechanism; never print vault content.
- SSH/ProxyJump: verify generated config and public key locally.
- WireGuard: check peer count and handshake evidence only after deployment gate.
- Compose: set required environment variables; never commit `.env`.
