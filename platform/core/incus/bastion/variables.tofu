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
