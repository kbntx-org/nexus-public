variable "state_passphrase" {
  description = "Passphrase that encrypts the state and plan files"
  type        = string
  sensitive   = true
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token"
  type        = string
  sensitive   = true
}

variable "incus_acme_cloudflare_api_token" {
  description = "Cloudflare API token Incus stores to renew its certificate, limited to editing DNS on the zone"
  type        = string
  sensitive   = true
}
