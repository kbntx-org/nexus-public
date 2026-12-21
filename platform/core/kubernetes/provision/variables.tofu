variable "state_passphrase" {
  description = "Passphrase that encrypts the state and plan files"
  type        = string
  sensitive   = true
}

variable "registry_node_password" {
  description = "Password the nodes use to pull images from the platform's registry"
  type        = string
  sensitive   = true
}
