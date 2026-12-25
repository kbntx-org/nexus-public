locals {
  zot_address = "10.0.0.7"
  zot_port    = 5000
}

resource "incus_storage_volume" "zot_config" {
  name    = "zot-config"
  project = local.incus_project
  pool    = local.incus_pool

  file {
    target_path = "/config.json"
    content     = file("${path.module}/config/zot.json")
    mode        = "0600"
  }

  file {
    target_path = "/htpasswd"
    content     = <<-HTPASSWD
      ci:${var.zot_ci_password_hash}
      node:${var.zot_node_password_hash}
    HTPASSWD
    mode        = "0600"
  }
}

resource "incus_storage_volume" "zot_metadata" {
  name    = "zot-metadata"
  project = local.incus_project
  pool    = local.incus_pool
}

resource "incus_instance" "zot" {
  name     = "zot"
  project  = local.incus_project
  image    = "ghcr:project-zot/zot:v2.1.24"
  profiles = []

  config = {
    "boot.autorestart"                  = "true"
    "boot.autostart"                    = "true"
    "environment.AWS_ACCESS_KEY_ID"     = var.zot_s3_access_key_id
    "environment.AWS_SECRET_ACCESS_KEY" = var.zot_s3_secret_access_key
    "limits.memory"                     = "2GiB"
  }

  device {
    name = "root"
    type = "disk"

    properties = {
      path = "/"
      pool = local.incus_pool
    }
  }

  device {
    name = "config"
    type = "disk"

    properties = {
      path     = "/etc/zot"
      pool     = local.incus_pool
      source   = incus_storage_volume.zot_config.name
      readonly = "true"
    }
  }

  device {
    name = "metadata"
    type = "disk"

    properties = {
      path   = "/var/lib/registry"
      pool   = local.incus_pool
      source = incus_storage_volume.zot_metadata.name
    }
  }

  device {
    name = "eth0"
    type = "nic"

    properties = {
      network         = local.incus_network
      "ipv4.address"  = local.zot_address
      "limits.egress" = "25Mbit"
      "security.acls" = "zot"
    }
  }

  # zot only reads its configuration when it starts.
  lifecycle {
    replace_triggered_by = [incus_storage_volume.zot_config]
  }
}
