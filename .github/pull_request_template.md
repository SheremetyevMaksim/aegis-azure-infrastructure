## Why

<!-- What problem or risk does this change address? -->

## Scope

<!-- List the files/components intentionally changed. -->

## Validation

- [ ] `python scripts/validate_repository.py`
- [ ] Terraform format/init-without-backend/validate where relevant
- [ ] Packer format/syntax where relevant
- [ ] Ansible syntax check where relevant
- [ ] Docker Compose config validation where relevant
- [ ] `git diff --check`
- [ ] Gitleaks / no secret values in diff

## Safety

- [ ] No Azure mutation was performed by this PR validation
- [ ] No `terraform apply/destroy/import`
- [ ] No `packer build`
- [ ] No remote Ansible execution
- [ ] Generated files and runtime credentials are not committed

## Rollback

<!-- Describe how to revert this change and any data/state implications. -->
