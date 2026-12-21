locals {
  node_patches = [
    # The disk image is already installed, and the provider always adds an install to /dev/sda.
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "UnattendedInstallConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion     = "v1alpha1"
      kind           = "KubeNetworkConfig"
      podSubnets     = [local.pod_subnet]
      serviceSubnets = [local.service_subnet]
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "RegistryAuthConfig"
      name       = local.registry_host
      username   = local.registry_username
      password   = var.registry_node_password
    }),
  ]

  kubeconfig = replace(
    talos_cluster_kubeconfig.nexus.kubeconfig_raw,
    local.cluster_endpoint,
    "https://${local.control_plane.address}:6443",
  )
}

resource "talos_machine_secrets" "nexus" {
  talos_version = local.talos_config_version
}

resource "talos_cluster" "nexus" {
  node                 = local.control_plane.address
  client_configuration = talos_machine_secrets.nexus.client_configuration
  kubernetes_version   = local.kubernetes_version

  depends_on = [talos_machine.control_plane, talos_machine.worker]
}

resource "talos_cluster_kubeconfig" "nexus" {
  node                 = local.control_plane.address
  client_configuration = talos_machine_secrets.nexus.client_configuration

  depends_on = [talos_cluster.nexus]
}

data "talos_client_configuration" "nexus" {
  cluster_name         = local.cluster_name
  client_configuration = talos_machine_secrets.nexus.client_configuration
  endpoints            = [local.control_plane.address]
  nodes                = concat([local.control_plane.address], [for node in local.worker_nodes : node.address])
}

output "kubeconfig" {
  value     = local.kubeconfig
  sensitive = true
}

output "talosconfig" {
  value     = data.talos_client_configuration.nexus.talos_config
  sensitive = true
}
