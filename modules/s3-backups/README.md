# s3-backups

Owns the `myles-homelab-backups` S3 bucket and its scoped IAM users and policies:

- `longhorn-backups/` — Longhorn incremental backups. The lifecycle rule never expires this prefix because Longhorn blocks are shared between snapshots; Longhorn prunes its own blocks.
- `vaultwarden/` — age-encrypted daily Vaultwarden backups written by `nixos`'s `homelab` host. Objects expire after `vaultwarden_backup_retention_days` (default 90 days).

The Vaultwarden IAM user can list only the `vaultwarden/` prefix and put/get objects under it. It cannot read Longhorn backups or delete anything; S3 lifecycle handles retention. The Longhorn user is unchanged and has no access to the Vaultwarden policy.

## Outputs to wire into `nixos`

`vaultwarden_backup_access_key_id` and `vaultwarden_backup_secret_access_key` (sensitive) feed `secrets/hosts/homelab.yaml` in `nixos` as `vaultwarden_backup_s3_access_key_id` and `vaultwarden_backup_s3_secret_access_key`. Read them with `terragrunt output` after this unit applies, then edit the sops file from `nixos`:

```bash
SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt nix shell nixpkgs#sops -c \
  sops secrets/hosts/homelab.yaml
```

`vaultwarden_backup_target_url` is `s3://myles-homelab-backups/vaultwarden/`.

## Bootstrap plan role

`bootstrap/oidc.tf` spells out the new IAM user and policy names so the `modules/s3-backups` plan role can read them during refresh. After changing this unit, apply `bootstrap/` by hand from a reviewed plan before relying on future branch plans; CI plans `bootstrap/` but never applies it.
