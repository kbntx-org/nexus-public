locals {
  bridge_address        = "10.0.0.1/16"
  incus_address         = split("/", local.bridge_address)[0]
  control_plane_host    = "nexus-control-plane.kbntx.com"
  control_plane_address = "10.0.0.10"
  zot_traefik_address   = "10.0.0.6"

  dnsmasq_records = [
    "host-record=${local.control_plane_host},${local.control_plane_address}",
    "host-record=${local.incus_host},${local.incus_address}",
  ]
}

resource "incus_network_acl" "block_home_network" {
  name        = "block-home-network"
  description = "Keeps the cluster out of the home network"

  egress = [
    {
      action      = "reject"
      destination = "192.168.0.0/16"
      state       = "enabled"
    },
  ]
}

resource "incus_network_acl" "zot" {
  name        = "zot"
  description = "Only lets zot's Traefik reach zot, and zot reach the internet"

  ingress = [
    {
      action           = "allow"
      source           = "${local.zot_traefik_address}/32"
      protocol         = "tcp"
      destination_port = "5000"
      state            = "enabled"
    },
  ]

  egress = [
    {
      action      = "drop"
      destination = "10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16"
      state       = "enabled"
    },
    {
      action           = "allow"
      protocol         = "tcp"
      destination_port = "443"
      state            = "enabled"
    },
  ]
}

resource "incus_network" "nexus" {
  name        = "nexus-vpc"
  description = "Nexus cluster nodes"
  type        = "bridge"

  config = {
    "ipv4.address"                         = local.bridge_address
    "ipv4.nat"                             = "true"
    "ipv6.address"                         = "none"
    "raw.dnsmasq"                          = join("\n", local.dnsmasq_records)
    "security.acls"                        = incus_network_acl.block_home_network.name
    "security.acls.default.egress.action"  = "allow"
    "security.acls.default.ingress.action" = "allow"
  }
}

resource "incus_project" "nexus" {
  name        = "nexus"
  description = "Nexus cluster"

  config = {
    "restricted"                 = "true"
    "restricted.networks.access" = incus_network.nexus.name
  }
}

output "network_name" {
  value = incus_network.nexus.name
}

output "control_plane_address" {
  value = local.control_plane_address
}

output "project_name" {
  value = incus_project.nexus.name
}
