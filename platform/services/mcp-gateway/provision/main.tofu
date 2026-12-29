locals {
  cloudflare_account_id       = "2bde0126da63a3a9c94029d14ea380db"
  administrator_email         = "redacted@example.com"
  claude_code_callback_port   = 8765
  github_identity_provider_id = one([for provider in data.cloudflare_zero_trust_access_identity_providers.all.result : provider.id if provider.type == "github"])
  client_id                   = cloudflare_zero_trust_access_application.mcp_gateway.saas_app.client_id
}

data "cloudflare_zero_trust_organization" "this" {
  account_id = local.cloudflare_account_id
}

data "cloudflare_zero_trust_access_identity_providers" "all" {
  account_id = local.cloudflare_account_id
}

resource "cloudflare_zero_trust_access_policy" "mcp_gateway_users" {
  account_id       = local.cloudflare_account_id
  name             = "MCP gateway users"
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

resource "cloudflare_zero_trust_access_application" "mcp_gateway" {
  account_id = local.cloudflare_account_id
  name       = "MCP gateway"
  type       = "saas"

  allowed_idps                = [local.github_identity_provider_id]
  auto_redirect_to_identity   = true
  allow_authenticate_via_warp = true

  saas_app = {
    auth_type                        = "oidc"
    redirect_uris                    = ["http://localhost:${local.claude_code_callback_port}/callback"]
    grant_types                      = ["authorization_code_with_pkce", "refresh_tokens"]
    scopes                           = ["openid", "email"]
    allow_pkce_without_client_secret = true
    access_token_lifetime            = "1h"

    refresh_token_options = {
      lifetime = "7d"
    }
  }

  policies = [{
    id         = cloudflare_zero_trust_access_policy.mcp_gateway_users.id
    precedence = 1
  }]
}

output "client_id" {
  value = local.client_id
}

output "issuer" {
  value = "https://${data.cloudflare_zero_trust_organization.this.auth_domain}/cdn-cgi/access/sso/oidc/${local.client_id}"
}
