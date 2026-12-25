locals {
  traefik_address      = "10.0.0.6"
  certificate_resolver = "letsencrypt"

  traefik_config = {
    log = {
      level  = "INFO"
      format = "json"
    }
    accessLog = {
      format = "json"
      fields = {
        headers = {
          defaultMode = "drop"
          names = {
            Referer         = "keep"
            User-Agent      = "keep"
            X-Forwarded-For = "keep"
            CF-IPCountry    = "keep"
          }
        }
      }
    }
    entryPoints = {
      websecure = {
        address = ":443"
        transport = {
          respondingTimeouts = {
            readTimeout = "15m"
          }
        }
      }
    }
    providers = {
      file = {
        filename = "/etc/traefik/routes.yaml"
      }
    }
    certificatesResolvers = {
      (local.certificate_resolver) = {
        acme = {
          email   = "redacted@example.com"
          storage = "/var/lib/traefik/acme.json"
          dnsChallenge = {
            provider  = "cloudflare"
            resolvers = ["1.1.1.1:53", "1.0.0.1:53"]
          }
        }
      }
    }
  }

  traefik_routes = {
    http = {
      routers = {
        zot = {
          rule        = "Host(`${local.registry_host}`)"
          entryPoints = ["websecure"]
          service     = "zot"
          tls = {
            certResolver = local.certificate_resolver
          }
        }
      }
      services = {
        zot = {
          loadBalancer = {
            servers = [{ url = "http://${local.zot_address}:${local.zot_port}" }]
          }
        }
      }
    }
  }
}

resource "incus_storage_volume" "traefik_config" {
  name    = "zot-traefik-config"
  project = local.incus_project
  pool    = local.incus_pool

  file {
    target_path = "/traefik.yaml"
    content     = yamlencode(local.traefik_config)
    mode        = "0600"
  }

  file {
    target_path = "/routes.yaml"
    content     = yamlencode(local.traefik_routes)
    mode        = "0600"
  }
}

resource "incus_storage_volume" "traefik_certificates" {
  name    = "zot-traefik-certificates"
  project = local.incus_project
  pool    = local.incus_pool
}

resource "incus_instance" "traefik" {
  name     = "zot-traefik"
  project  = local.incus_project
  image    = "docker:traefik:v3.8.3"
  profiles = []

  config = {
    "boot.autorestart"             = "true"
    "boot.autostart"               = "true"
    "environment.CF_DNS_API_TOKEN" = var.incus_acme_cloudflare_api_token
    "limits.memory"                = "256MiB"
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
      path     = "/etc/traefik"
      pool     = local.incus_pool
      source   = incus_storage_volume.traefik_config.name
      readonly = "true"
    }
  }

  device {
    name = "certificates"
    type = "disk"

    properties = {
      path   = "/var/lib/traefik"
      pool   = local.incus_pool
      source = incus_storage_volume.traefik_certificates.name
    }
  }

  device {
    name = "eth0"
    type = "nic"

    properties = {
      network        = local.incus_network
      "ipv4.address" = local.traefik_address
    }
  }

  # Traefik only reads its static configuration when it starts.
  lifecycle {
    replace_triggered_by = [incus_storage_volume.traefik_config]
  }
}
