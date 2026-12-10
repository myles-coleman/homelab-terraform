# Cold-cluster seed, not a continuously owned unit.
#
# Once ArgoCD is running it installs itself: manifests/cluster/argocd/ in
# myles-coleman/homelab-cluster is the source of truth and the generated
# `argocd` Application applies it. This unit exists only to create the thing that
# can then own everything, because a cluster with no ArgoCD cannot be reconciled
# by ArgoCD. CI excludes it from `apply --all` (deploy.yaml) so Helm and ArgoCD
# are never two writers of the same objects; apply it by hand, from this
# directory, only to rebuild a cold cluster.
resource "kubernetes_namespace" "argocd" {
  metadata {
    name = "argocd"
  }
}

# 10.11.7 is the newest chart whose appVersion is ArgoCD v3.5.7; chart 10.12.0
# and later already track v3.6.x. The chart version, not an image tag, is what
# selects the ArgoCD release - keep this pin and that sentence together.
resource "helm_release" "argocd" {
  name         = "argocd"
  repository   = "https://argoproj.github.io/argo-helm"
  chart        = "argo-cd"
  version      = "10.11.7"
  timeout      = 1200
  force_update = true
  atomic       = true
  namespace    = kubernetes_namespace.argocd.id
  # argocd-secret is owned by the ExternalSecret that the `argocd-secret`
  # Application creates from Vaultwarden (manifests/cluster/argocd-secret in
  # myles-coleman/homelab-cluster): the OIDC client secret that the external Dex
  # validates, plus server.secretkey. Terraform used to seed the client secret
  # from random_password and ESO then overwrote it - two owners, plus a window on
  # every apply where ArgoCD held a secret Dex no longer accepted. The bundled
  # dex-server must not reference either key: it is not the identity provider
  # (configs.cm.oidc.config points at the external Dex), so a cold install has
  # nothing to wait for before ESO runs. See configs.secret below: the seed
  # renders the Secret object so the release can come up, and the steady-state
  # values turn that off once ESO exists.
  values = [<<EOF
# Chart 10.0.0 flipped this default to true, so the upgrade created six
# NetworkPolicies in the argocd namespace. The cluster CNI is k3s' embedded
# flannel, which only accepts NetworkPolicy objects and does not enforce them,
# so they are inert today. Declared here so the change is a reviewed line
# instead of a silent chart-default shift; set false to opt out.
global:
  networkPolicy:
    create: true

server:
  replicas: 1
  metrics:
    enabled: true

controller:
  replicas: 1
  metrics:
    enabled: true

repoServer:
  replicas: 1
  metrics:
    enabled: true

dex:
  metrics:
    enabled: true

# configs.secret.extra must stay non-empty. The chart's argocd-secret template
# only emits a `data:` block when one of its configs.secret.* values is set (see
# templates/argocd-configs/argocd-secret.yaml and its warning "Setting a blank
# data again will wipe admin password/key/cert"). With an empty extra the
# rendered Secret carries no data at all, and Helm's three-way merge nulls the
# whole map - which deletes server.secretkey, the key ArgoCD generates for
# itself on first start and every component reads. That is exactly what happened
# when the client secret was moved to ESO: dex crashlooped on
# "server.secretkey is missing". The clientID below is not a secret; it is kept
# to hold the data block open. clientSecret stays owned by the ExternalSecret.
configs:
  secret:
    # True here, false in the steady-state values (homelab-cluster
    # manifests/cluster/argocd/values.yaml). The seed installs onto a cluster
    # with no External Secrets Operator yet, so the chart has to create the
    # Secret object or argocd-server has nothing to write server.secretkey into
    # before `atomic` decides the release is unhealthy. Once ESO is running, the
    # `argocd` Application's values set this to false, so the chart stops
    # rendering the Secret and ESO plus argocd-server own its data.
    createSecret: true
    extra:
      oidc.sso.clientID: argocd

  cm:
    exec.enabled: true
    admin.enabled: true
    accounts.admin: apiKey

    url: https://${var.argocd_host}
    oidc.config: |
      name: Dex
      issuer: ${var.dex_url}
      clientID: argocd
      clientSecret: $oidc.sso.clientSecret
      requestedScopes: ["openid", "profile", "email", "groups"]

      allowedAudiences:
      - argocd
      - kubernetes

  rbac:
    policy.csv: |
      g, ${var.github_username}, role:admin
      g, Cgg0NDUwNTg1NRIGZ2l0aHVi, role:admin
    policy.default: role:readonly

  params:
    "server.insecure": true

  # This chart renders argocd-secret from configs.secret.* only: it never renders
  # server.secretkey, and it renders admin.password only when
  # configs.secret.argocdServerAdminPassword is set. Both are instead written into
  # the live Secret by argocd-server at startup (InitializeSettings). With
  # force_update below, the provider runs `helm upgrade --force`, and helm
  # replaces every object in the release instead of patching it - so an apply
  # rebuilds the Secret's data from the manifest and drops those keys, which
  # surfaces as "server.secretkey is missing" on every API call that loads
  # settings.
  #
  # The seed renders argocd-secret (configs.secret.createSecret: true above) so
  # a cold install can start without ESO: argocd-server fills server.secretkey
  # and admin.password into the live Secret at startup. The steady-state values
  # in homelab-cluster set createSecret: false instead, so the chart stops
  # rendering it and ESO owns the OIDC client secret the external Dex validates.
  # Neither value is rendered here that belongs to ESO.
EOF
  ]

  # Seed only: once ArgoCD is running the `argocd` Application in
  # myles-coleman/homelab-cluster owns this release. Ignore every attribute so a
  # later `terragrunt apply` - or a Renovate bump to the pin above - cannot
  # rewrite the live install with `helm upgrade --force`. If the release is
  # deleted out of band Terraform still plans a create, which is the recovery
  # path for a rebuilt cluster.
  lifecycle {
    ignore_changes = all
  }
}
