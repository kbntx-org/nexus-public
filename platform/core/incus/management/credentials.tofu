resource "tls_private_key" "atlantis" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P384"
}

resource "tls_self_signed_cert" "atlantis" {
  private_key_pem       = tls_private_key.atlantis.private_key_pem
  validity_period_hours = 10 * 365 * 24
  allowed_uses          = ["client_auth"]

  subject {
    common_name = "atlantis"
  }
}

resource "incus_certificate" "atlantis" {
  name        = "atlantis"
  description = "Atlantis, limited to the Nexus project"
  certificate = tls_self_signed_cert.atlantis.cert_pem
  restricted  = true
  projects    = [incus_project.nexus.name]
}

output "atlantis_client_certificate" {
  value = tls_self_signed_cert.atlantis.cert_pem
}

output "atlantis_client_key" {
  value     = tls_private_key.atlantis.private_key_pem
  sensitive = true
}
