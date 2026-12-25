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
  description = "Cloudflare API token Traefik uses to renew its certificate, limited to editing DNS on the zone"
  type        = string
  sensitive   = true
}

variable "zot_s3_access_key_id" {
  description = "Access key ID of the registry's R2 bucket"
  type        = string
  sensitive   = true
}

variable "zot_s3_secret_access_key" {
  description = "Secret access key of the registry's R2 bucket"
  type        = string
  sensitive   = true
}

variable "zot_ci_password_hash" {
  description = "Bcrypt hash of the password CI pushes images with"
  type        = string
  sensitive   = true
}

variable "zot_node_password_hash" {
  description = "Bcrypt hash of the password the nodes pull images with"
  type        = string
  sensitive   = true
}
