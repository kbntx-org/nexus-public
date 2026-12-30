locals {
  versions_file      = file("${path.module}/../../../../.config/mise/conf.d/kubernetes.toml")
  kubernetes_version = regex("(?m)^kubernetes_version = \"(.+)\"$", local.versions_file)[0]
  talos_version      = regex("(?m)^talos_version = \"(.+)\"$", local.versions_file)[0]

  cluster_name     = "nexus"
  cluster_endpoint = "https://nexus-control-plane.kbntx.com:6443"

  # Format of the generated machine config. It stays at the version the cluster was created with.
  talos_config_version = "v1.14"

  incus_project = "nexus"
  incus_network = "nexus-vpc"
  incus_pool    = "local"

  registry_host     = "registry.kbntx.com"
  registry_username = "node"

  pod_subnet     = "10.42.0.0/16"
  service_subnet = "10.43.0.0/16"
}
