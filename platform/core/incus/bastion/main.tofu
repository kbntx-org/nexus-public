locals {
  cloudflare_account_id = "2bde0126da63a3a9c94029d14ea380db"
  bastion_address       = "10.0.0.5"
  control_plane_route   = "10.0.0.10/32"
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "bastion" {
  account_id = local.cloudflare_account_id
  name       = "nexus-bastion"
  config_src = "cloudflare"
}

data "cloudflare_zero_trust_tunnel_cloudflared_token" "bastion" {
  account_id = local.cloudflare_account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.bastion.id
}

resource "cloudflare_zero_trust_tunnel_cloudflared_route" "control_plane" {
  account_id = local.cloudflare_account_id
  network    = local.control_plane_route
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.bastion.id
  comment    = "Nexus control plane on the NUC"
}

resource "incus_instance" "bastion" {
  name     = "bastion"
  project  = "nexus"
  image    = "docker:cloudflare/cloudflared:2026.12.2"
  profiles = []

  config = {
    "boot.autostart"           = "true"
    "limits.memory"            = "256MiB"
    "oci.entrypoint"           = "cloudflared tunnel run"
    "environment.TUNNEL_TOKEN" = data.cloudflare_zero_trust_tunnel_cloudflared_token.bastion.token
  }

  device {
    name = "root"
    type = "disk"

    properties = {
      path = "/"
      pool = "local"
    }
  }

  device {
    name = "eth0"
    type = "nic"

    properties = {
      network        = "nexus-vpc"
      "ipv4.address" = local.bastion_address
    }
  }
}
