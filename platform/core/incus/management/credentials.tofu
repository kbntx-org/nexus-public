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

resource "tls_private_key" "incus_csi" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P384"
}

resource "tls_self_signed_cert" "incus_csi" {
  private_key_pem       = tls_private_key.incus_csi.private_key_pem
  validity_period_hours = 10 * 365 * 24
  allowed_uses          = ["client_auth"]

  subject {
    common_name = "incus-csi"
  }
}

resource "incus_certificate" "incus_csi" {
  name        = "incus-csi"
  description = "CSI driver, limited to the Nexus project"
  certificate = tls_self_signed_cert.incus_csi.cert_pem
  restricted  = true
  projects    = [incus_project.nexus.name]
}

output "incus_csi_client_certificate" {
  value = tls_self_signed_cert.incus_csi.cert_pem
}

output "incus_csi_client_key" {
  value     = tls_private_key.incus_csi.private_key_pem
  sensitive = true
}

resource "tls_private_key" "monitoring" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P384"
}

resource "tls_self_signed_cert" "monitoring" {
  private_key_pem       = tls_private_key.monitoring.private_key_pem
  validity_period_hours = 10 * 365 * 24
  allowed_uses          = ["client_auth"]

  subject {
    common_name = "monitoring"
  }
}

resource "incus_certificate" "monitoring" {
  name        = "monitoring"
  description = "Alloy, limited to reading metrics"
  type        = "metrics"
  certificate = tls_self_signed_cert.monitoring.cert_pem
}

output "monitoring_client_certificate" {
  value = tls_self_signed_cert.monitoring.cert_pem
}

output "monitoring_client_key" {
  value     = tls_private_key.monitoring.private_key_pem
  sensitive = true
}
