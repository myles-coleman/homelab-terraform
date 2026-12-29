# aws-cost

Owns the read-only AWS identity used by the cost exporter CronJob in
`homelab-cluster` (`manifests/cluster/signoz-k8s-infra/cost-exporter-*.yaml`):

- IAM user `homelab-k3s-cluster-aws-cost-exporter`
- managed policy `homelab-k3s-cluster-aws-cost-read-policy`, granting only
  `ce:GetCostAndUsage` (Cost Explorer is account-scoped, so the resource is `*`)
- one access key for that user

The exporter reads daily `UnblendedCost` grouped by `SERVICE` and publishes it
to SigNoz for the `costs` dashboard unit in `modules/signoz-dashboards/costs`.

## Wiring the key into the cluster

After this unit applies, read the two outputs and put them in the Vaultwarden
`Cost exporter` login item (custom fields `aws-access-key-id` and
`aws-secret-access-key`). Do not write them into any file in either repository.

```bash
cd modules/aws-cost
terragrunt output access_key_id
terragrunt output -raw secret_access_key
```

The cluster's `cost-exporter-secrets` ExternalSecret reads the item's UUID; see
`homelab-cluster/docs/operator-guide/runbooks/cost-tracking.md`.

## Bootstrap plan role

`bootstrap/oidc.tf` spells out the IAM user and policy names so the
`modules/aws-cost` plan role can read them during refresh. After changing this
unit, apply `bootstrap/` by hand from a reviewed plan before relying on future
branch plans; CI plans `bootstrap/` but never applies it.

## Cost of collecting

AWS charges $0.01 per Cost Explorer API request. The exporter runs once a day,
so the feed itself adds about $0.30/month to the bill, which the dashboard's
AWS service breakdown also shows.
