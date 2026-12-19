variable "state_passphrase" {
  description = "Passphrase that encrypts the state and plan files"
  type        = string
  sensitive   = true
}
