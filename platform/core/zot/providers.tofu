terraform {
  required_version = "1.13.9"

  required_providers {
    incus = {
      source  = "lxc/incus"
      version = "~> 1.2"
    }

    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.29"
    }
  }
}

provider "incus" {
  default_remote = "nuc"

  remote {
    name = "nuc"
  }

  remote {
    name     = "docker"
    address  = "https://docker.io"
    protocol = "oci"
  }

  remote {
    name     = "ghcr"
    address  = "https://ghcr.io"
    protocol = "oci"
  }
}

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

terraform {
  backend "s3" {
    endpoints = {
      s3 = "https://2bde0126da63a3a9c94029d14ea380db.eu.r2.cloudflarestorage.com"
    }
    bucket                      = "nexus-terraform-state"
    key                         = "registry/state/terraform.tfstate"
    region                      = "eeur"
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
    use_path_style              = true
  }
}

terraform {
  encryption {
    key_provider "pbkdf2" "passphrase" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "default" {
      keys = key_provider.pbkdf2.passphrase
    }

    state {
      method   = method.aes_gcm.default
      enforced = true
    }

    plan {
      method   = method.aes_gcm.default
      enforced = true
    }
  }
}
