locals {
  private_hosts = {
    control_plane = {
      host       = local.control_plane_host
      address    = local.control_plane_address
      precedence = 2000
    }
    incus = {
      host       = local.incus_host
      address    = local.incus_address
      precedence = 2001
    }
  }
}

resource "cloudflare_zero_trust_gateway_policy" "private_host" {
  for_each = local.private_hosts

  account_id = local.cloudflare_account_id
  name       = "Resolve ${each.value.host} privately"
  action     = "override"
  enabled    = true
  precedence = each.value.precedence
  filters    = ["dns"]
  traffic    = "dns.fqdn == \"${each.value.host}\""

  rule_settings = {
    override_ips = [each.value.address]
  }
}
