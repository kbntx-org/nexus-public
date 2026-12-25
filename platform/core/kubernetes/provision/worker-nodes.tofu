locals {
  worker_nodes = {
    "${local.cluster_name}-general-0" = {
      address = "10.0.0.20"
      cpu     = 10
      memory  = "16GiB"
      disk    = "200GiB"
      image   = data.talos_image_factory_urls.nexus.urls.installer
      patches = []
    }
    "${local.cluster_name}-sandbox-0" = {
      address = "10.0.0.30"
      cpu     = 8
      memory  = "28GiB"
      disk    = "200GiB"
      image   = data.talos_image_factory_urls.kata.urls.installer
      patches = concat(local.sandbox_patches, local.kata_patches)
    }
  }

  sandbox_patches = [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "KubeNodeConfig"
      labels = {
        sandbox-support = "true"
      }
      taints = {
        sandbox-support = "true:NoSchedule"
      }
    }),
  ]

  kata_patches = [
    yamlencode({
      apiVersion = "v1alpha1"
      kind       = "CRICustomizationConfig"
      name       = "kata-ebpf"
      content    = <<-TOML
        [plugins."io.containerd.cri.v1.runtime".containerd.runtimes.kata-ebpf]
        runtime_type = "io.containerd.kata.v2"
        privileged_without_host_devices = true
        [plugins."io.containerd.cri.v1.runtime".containerd.runtimes.kata-ebpf.options]
        ConfigPath = "/var/lib/kata-ebpf/configuration.toml"
      TOML
    }),
  ]
}

resource "incus_instance" "worker" {
  for_each = local.worker_nodes

  name     = each.key
  project  = local.incus_project
  type     = "virtual-machine"
  image    = incus_image.talos.fingerprint
  profiles = []

  config = {
    "boot.autostart"       = "true"
    "boot.stop.priority"   = "1"
    "cloud-init.user-data" = data.talos_machine_configuration.worker[each.key].machine_configuration
    "limits.cpu"           = tostring(each.value.cpu)
    "limits.memory"        = each.value.memory
    "security.secureboot"  = "false"
  }

  device {
    name = "root"
    type = "disk"

    properties = {
      path = "/"
      pool = local.incus_pool
      size = each.value.disk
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
      "ipv4.address" = each.value.address
    }
  }

  lifecycle {
    ignore_changes = [image, config["cloud-init.user-data"], device]
  }
}

data "talos_machine_configuration" "worker" {
  for_each = local.worker_nodes

  cluster_name       = local.cluster_name
  cluster_endpoint   = local.cluster_endpoint
  machine_type       = "worker"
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
        hostname   = each.key
      }),
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "KubeletConfig"
        config = {
          shutdownGracePeriod             = "5m"
          shutdownGracePeriodCriticalPods = "30s"
        }
      }),
      yamlencode({
        apiVersion = "v1alpha1"
        kind       = "UserVolumeConfig"
        name       = "local-path-provisioner"
        volumeType = "directory"
      }),
    ],
    each.value.patches,
  )
}

resource "talos_machine" "worker" {
  for_each = local.worker_nodes

  node                            = each.value.address
  endpoint                        = local.control_plane.address
  client_configuration            = talos_machine_secrets.nexus.client_configuration
  machine_configuration           = data.talos_machine_configuration.worker[each.key].machine_configuration
  image                           = each.value.image
  drain_on_upgrade                = false
  ignore_kubernetes_upgrade_drift = true

  on_destroy = {
    reset    = true
    graceful = true
    reboot   = false
  }

  # The control plane relays the calls, so it has to be up first.
  depends_on = [talos_machine.control_plane]

  lifecycle {
    # The architecture only changes in a plan that replaces the VM. Watching the whole VM would also reset
    # the node, and erase its volumes, when the VM is resized.
    replace_triggered_by = [incus_instance.worker[each.key].architecture]
  }
}
