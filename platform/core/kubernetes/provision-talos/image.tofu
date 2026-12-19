locals {
  image_directory = "${path.module}/.generated/${local.talos_version}-${talos_image_factory_schematic.nexus.id}"
}

resource "talos_image_factory_schematic" "nexus" {}

data "talos_image_factory_urls" "nexus" {
  schematic_id      = talos_image_factory_schematic.nexus.id
  talos_version     = local.talos_version
  platform          = "nocloud"
  disk_image_format = "qcow2"
}

resource "terraform_data" "talos_image" {
  triggers_replace = data.talos_image_factory_urls.nexus.urls.disk_image

  provisioner "local-exec" {
    command = "${path.module}/config/download-talos-image.sh"

    environment = {
      IMAGE_URL       = data.talos_image_factory_urls.nexus.urls.disk_image
      IMAGE_DIRECTORY = local.image_directory
    }
  }
}

resource "incus_image" "talos" {
  project = local.incus_project

  source_file = {
    data_path     = "${local.image_directory}/disk.qcow2"
    metadata_path = "${local.image_directory}/metadata.tar.gz"
  }

  depends_on = [terraform_data.talos_image]
}
