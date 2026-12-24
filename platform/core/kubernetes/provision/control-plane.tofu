locals {
  control_plane = {
    name    = "${local.cluster_name}-control-plane"
    address = "10.0.0.10"
    cpu     = 4
    memory  = "6GiB"
    disk    = "40GiB"
  }

  control_plane_patches = [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeFlannelCNIConfig"
      "$patch"   = "delete"
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeProxyConfig"
      enabled    = false
    }),
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeAdmissionControlConfig"
      name       = "PodSecurity"
      "$patch"   = "delete"
    }),
  ]
}

resource "incus_instance" "control_plane" {
  name     = local.control_plane.name
  project  = local.incus_project
  type     = "virtual-machine"
  image    = incus_image.talos.fingerprint
  profiles = []

  config = {
    "boot.autostart"       = "true"
    "boot.stop.priority"   = "0"
    "cloud-init.user-data" = data.talos_machine_configuration.control_plane.machine_configuration
    "limits.cpu"           = tostring(local.control_plane.cpu)
    "limits.memory"        = local.control_plane.memory
    "security.secureboot"  = "false"
  }

  device {
    name = "root"
    type = "disk"

    properties = {
      path = "/"
      pool = local.incus_pool
      size = local.control_plane.disk
    }
  }

  device {
    name = "config"
    type = "disk"

    properties = {
      source = "cloud-init:config"
    }
  }

  device {
    name = "eth0"
    type = "nic"

    properties = {
      network        = local.incus_network
      "ipv4.address" = local.control_plane.address
    }
  }

  # Only the first boot reads these: talos_machine upgrades Talos and updates its config in place.
  lifecycle {
    ignore_changes = [image, config["cloud-init.user-data"]]
  }
}

data "talos_machine_configuration" "control_plane" {
  cluster_name       = local.cluster_name
  cluster_endpoint   = local.cluster_endpoint
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.nexus.machine_secrets
  talos_version      = local.talos_config_version
  kubernetes_version = local.kubernetes_version

  config_patches = concat(
    local.node_patches,
    [
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "HostnameConfig"
        auto       = "off"
        hostname   = local.control_plane.name
      }),
    ],
    local.control_plane_patches,
  )
}

resource "talos_machine" "control_plane" {
  node                            = local.control_plane.address
  client_configuration            = talos_machine_secrets.nexus.client_configuration
  machine_configuration           = data.talos_machine_configuration.control_plane.machine_configuration
  image                           = data.talos_image_factory_urls.nexus.urls.installer
  drain_on_upgrade                = false
  ignore_kubernetes_upgrade_drift = true

  lifecycle {
    # The architecture only changes in a plan that replaces the VM. Watching the whole VM would also
    # replace this resource when the VM is resized.
    replace_triggered_by = [incus_instance.control_plane.architecture]
  }
}
