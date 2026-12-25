locals {
  cloudflare_zone_id = "d989ee0321d203608502ea911a3ccc90"
  registry_host      = "registry.kbntx.com"

  incus_project = "nexus"
  incus_network = "nexus-vpc"
  incus_pool    = "local"
}

resource "cloudflare_dns_record" "registry" {
  zone_id = local.cloudflare_zone_id
  name    = local.registry_host
  type    = "A"
  content = local.traefik_address
  ttl     = 300
  proxied = false
}
