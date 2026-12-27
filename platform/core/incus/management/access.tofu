locals {
  cloudflare_account_id       = "2bde0126da63a3a9c94029d14ea380db"
  incus_host                  = "incus-os.kbntx.com"
  incus_port                  = 8443
  incus_metrics_port          = 8444
  administrator_email         = "redacted@example.com"
  github_identity_provider_id = one([for provider in data.cloudflare_zero_trust_access_identity_providers.all.result : provider.id if provider.type == "github"])
  incus_oidc_client_id        = cloudflare_zero_trust_access_application.incus.saas_app.client_id
}

data "cloudflare_zero_trust_organization" "this" {
  account_id = local.cloudflare_account_id
}

data "cloudflare_zero_trust_access_identity_providers" "all" {
  account_id = local.cloudflare_account_id
}

resource "cloudflare_zero_trust_access_policy" "incus_administrators" {
  account_id       = local.cloudflare_account_id
  name             = "Incus administrators"
  decision         = "allow"
  session_duration = "24h"

  include = [{
    github_organization = {
      name                 = "kbntx-org"
      team                 = "platform"
      identity_provider_id = local.github_identity_provider_id
    }
  }]

  require = [{
    email = {
      email = local.administrator_email
    }
  }]
}

resource "cloudflare_zero_trust_access_application" "incus" {
  account_id = local.cloudflare_account_id
  name       = "Incus"
  type       = "saas"

  allowed_idps                = [local.github_identity_provider_id]
  auto_redirect_to_identity   = true
  allow_authenticate_via_warp = true

  saas_app = {
    auth_type                        = "oidc"
    redirect_uris                    = ["https://${local.incus_host}:${local.incus_port}/oidc/callback"]
    grant_types                      = ["authorization_code_with_pkce", "refresh_tokens"]
    scopes                           = ["openid", "email"]
    allow_pkce_without_client_secret = true
    access_token_lifetime            = "1h"

    refresh_token_options = {
      lifetime = "7d"
    }
  }

  policies = [{
    id         = cloudflare_zero_trust_access_policy.incus_administrators.id
    precedence = 1
  }]
}

resource "incus_server" "nuc" {
  config = {
    "core.metrics_address" = ":${local.incus_metrics_port}"

    "oidc.issuer"    = "https://${data.cloudflare_zero_trust_organization.this.auth_domain}/cdn-cgi/access/sso/oidc/${local.incus_oidc_client_id}"
    "oidc.client.id" = local.incus_oidc_client_id
    "oidc.scopes"    = "openid,email,offline_access"

    "acme.agree_tos"            = "true"
    "acme.domain"               = local.incus_host
    "acme.email"                = local.administrator_email
    "acme.challenge"            = "DNS-01"
    "acme.provider"             = "cloudflare"
    "acme.provider.environment" = "CLOUDFLARE_DNS_API_TOKEN=${var.incus_acme_cloudflare_api_token}"
  }
}
