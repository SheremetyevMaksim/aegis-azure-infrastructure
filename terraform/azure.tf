
provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }
  subscription_id = var.azure_subscription_id
}

locals {
  common_tags = {
    project     = "aegis"
    environment = "demo"
    managed_by  = "terraform"
    owner       = "capstone-team"
  }
  storage_location = coalesce(var.azure_storage_location, var.azure_locations[2])
  # A storage-only location override intentionally decouples r3 from the
  # Gallery replication set and therefore selects the Gen2 marketplace base.
  storage_uses_marketplace_image = var.azure_storage_location != null
}

resource "azurerm_resource_group" "r1" {
  name     = "${var.project_name}-az-r1"
  location = var.azure_locations[0]
  tags     = merge(local.common_tags, { region_role = "r1" })
}

resource "azurerm_resource_group" "r2" {
  name     = "${var.project_name}-az-r2"
  location = var.azure_locations[1]
  tags     = merge(local.common_tags, { region_role = "r2" })
}

resource "azurerm_resource_group" "r3" {
  name     = "aegis-demo-r3-storage-rg"
  location = local.storage_location
  tags     = merge(local.common_tags, { region_role = "r3" })
}

resource "azurerm_virtual_network" "v1" {
  name                = "aegis-demo-r1-network-vnet"
  location            = azurerm_resource_group.r1.location
  resource_group_name = azurerm_resource_group.r1.name
  address_space       = ["10.10.0.0/16"]
  tags                = merge(local.common_tags, { region_role = "r1" })
}

resource "azurerm_virtual_network" "v2" {
  name                = "vnet-r2"
  location            = azurerm_resource_group.r2.location
  resource_group_name = azurerm_resource_group.r2.name
  address_space       = ["10.11.0.0/16"]
  tags                = merge(local.common_tags, { region_role = "r2", legacy_name = "vnet-r2" })
}

resource "azurerm_virtual_network" "v3" {
  name                = "aegis-demo-r3-storage-vnet"
  location            = azurerm_resource_group.r3.location
  resource_group_name = azurerm_resource_group.r3.name
  address_space       = ["10.12.0.0/16"]
  tags                = merge(local.common_tags, { region_role = "r3" })
}

resource "azurerm_virtual_network_peering" "p12" {
  name                         = "aegis-demo-r1-to-r2-peering"
  resource_group_name          = azurerm_resource_group.r1.name
  virtual_network_name         = azurerm_virtual_network.v1.name
  remote_virtual_network_id    = azurerm_virtual_network.v2.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "p21" {
  name                         = "aegis-demo-r2-to-r1-peering"
  resource_group_name          = azurerm_resource_group.r2.name
  virtual_network_name         = azurerm_virtual_network.v2.name
  remote_virtual_network_id    = azurerm_virtual_network.v1.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "p13" {
  name                         = "aegis-demo-r1-to-r3-storage-peering"
  resource_group_name          = azurerm_resource_group.r1.name
  virtual_network_name         = azurerm_virtual_network.v1.name
  remote_virtual_network_id    = azurerm_virtual_network.v3.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "p31" {
  name                         = "aegis-demo-r3-storage-to-r1-peering"
  resource_group_name          = azurerm_resource_group.r3.name
  virtual_network_name         = azurerm_virtual_network.v3.name
  remote_virtual_network_id    = azurerm_virtual_network.v1.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "p23" {
  name                         = "aegis-demo-r2-to-r3-storage-peering"
  resource_group_name          = azurerm_resource_group.r2.name
  virtual_network_name         = azurerm_virtual_network.v2.name
  remote_virtual_network_id    = azurerm_virtual_network.v3.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_virtual_network_peering" "p32" {
  name                         = "aegis-demo-r3-storage-to-r2-peering"
  resource_group_name          = azurerm_resource_group.r3.name
  virtual_network_name         = azurerm_virtual_network.v3.name
  remote_virtual_network_id    = azurerm_virtual_network.v2.id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
}

resource "azurerm_subnet" "s1" {
  name                 = "aegis-demo-r1-network-subnet"
  resource_group_name  = azurerm_resource_group.r1.name
  virtual_network_name = azurerm_virtual_network.v1.name
  address_prefixes     = ["10.10.1.0/24"]
}

resource "azurerm_subnet" "s2" {
  name                 = "sub2"
  resource_group_name  = azurerm_resource_group.r2.name
  virtual_network_name = azurerm_virtual_network.v2.name
  address_prefixes     = ["10.11.1.0/24"]
}

resource "azurerm_subnet" "s3" {
  name                 = "aegis-demo-r3-storage-subnet"
  resource_group_name  = azurerm_resource_group.r3.name
  virtual_network_name = azurerm_virtual_network.v3.name
  address_prefixes     = ["10.12.1.0/24"]
}

resource "azurerm_public_ip" "app" {
  name                = "aegis-demo-r1-app-pip"
  location            = azurerm_resource_group.r1.location
  resource_group_name = azurerm_resource_group.r1.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = merge(local.common_tags, { region_role = "r1" })
}

resource "azurerm_network_security_group" "nsg1" {
  name                = "aegis-demo-r1-public-nsg"
  location            = azurerm_resource_group.r1.location
  resource_group_name = azurerm_resource_group.r1.name
  tags                = merge(local.common_tags, { region_role = "r1" })
  security_rule {
    name                       = "ssh"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = var.operator_ip
    source_port_range          = "*"
    destination_port_range     = "22"
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "grafana"
    priority                   = 105
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = var.operator_ip
    source_port_range          = "*"
    destination_port_range     = "3000"
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "http"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = "*"
    source_port_range          = "*"
    destination_port_range     = "80"
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "https"
    priority                   = 115
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = "*"
    source_port_range          = "*"
    destination_port_range     = "443"
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "wireguard"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Udp"
    source_address_prefixes    = local.aegis_vnet_cidrs
    source_port_range          = "*"
    destination_port_range     = "51820"
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_security_group" "nsg_internal" {
  for_each            = { r1 = azurerm_resource_group.r1, r2 = azurerm_resource_group.r2, r3 = azurerm_resource_group.r3 }
  name                = each.key == "r3" ? "aegis-demo-r3-storage-nsg" : "aegis-demo-${each.key}-private-nsg"
  location            = each.value.location
  resource_group_name = each.value.name
  tags                = merge(local.common_tags, { region_role = each.key })
  security_rule {
    name                       = "ssh-from-vnet"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefixes    = local.aegis_vnet_cidrs
    source_port_range          = "*"
    destination_port_range     = "22"
    destination_address_prefix = "*"
  }
  security_rule {
    name                       = "wireguard"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Udp"
    source_address_prefixes    = local.aegis_vnet_cidrs
    source_port_range          = "*"
    destination_port_range     = "51820"
    destination_address_prefix = "*"
  }
}

locals {
  aegis_vnet_cidrs = sort(tolist(setunion(
    azurerm_virtual_network.v1.address_space,
    azurerm_virtual_network.v2.address_space,
    azurerm_virtual_network.v3.address_space
  )))
  az_vms = {
    app     = { region_role = "r1", rg = azurerm_resource_group.r1, sub = azurerm_subnet.s1.id, pip = azurerm_public_ip.app.id, disks = { monitor = { lun = 10, size = 16 } } }
    db      = { region_role = "r1", rg = azurerm_resource_group.r1, sub = azurerm_subnet.s1.id, pip = null, disks = { pgsql = { lun = 10, size = 16 }, mongo = { lun = 11, size = 16 }, redis = { lun = 12, size = 16 } } }
    kafka   = { region_role = "r2", rg = azurerm_resource_group.r2, sub = azurerm_subnet.s2.id, pip = null, disks = { jbod0 = { lun = 10, size = 16 }, jbod1 = { lun = 11, size = 16 } } }
    etcd    = { region_role = "r2", rg = azurerm_resource_group.r2, sub = azurerm_subnet.s2.id, pip = null, disks = { etcd = { lun = 10, size = 16 } } }
    storage = { region_role = "r3", rg = azurerm_resource_group.r3, sub = azurerm_subnet.s3.id, pip = null, disks = { raid0 = { lun = 10, size = 16 }, raid1 = { lun = 11, size = 16 }, raid2 = { lun = 12, size = 16 } } }
  }
  az_disks_flat = flatten([
    for vm_k, vm_v in local.az_vms : [
      for d_k, d_v in vm_v.disks : {
        vm          = vm_k
        disk        = d_k
        lun         = d_v.lun
        size        = d_v.size
        rg          = vm_v.rg
        region_role = vm_v.region_role
      }
    ]
  ])
}

resource "azurerm_network_interface" "nics" {
  for_each            = local.az_vms
  name                = "aegis-demo-${each.value.region_role}-${each.key}-nic"
  location            = each.value.rg.location
  resource_group_name = each.value.rg.name
  tags                = merge(local.common_tags, { region_role = each.value.region_role })

  ip_configuration {
    name                          = "internal"
    subnet_id                     = each.value.sub
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = each.value.pip
  }
}

resource "azurerm_network_interface_security_group_association" "app" {
  network_interface_id      = azurerm_network_interface.nics["app"].id
  network_security_group_id = azurerm_network_security_group.nsg1.id
}

resource "azurerm_network_interface_security_group_association" "private" {
  for_each = { db = "r1", kafka = "r2", etcd = "r2", storage = "r3" }

  network_interface_id      = azurerm_network_interface.nics[each.key].id
  network_security_group_id = azurerm_network_security_group.nsg_internal[each.value].id
}
data "azurerm_shared_image_version" "latest" {
  name                = var.azure_gallery_image_version
  image_name          = "aegis-ubuntu-base"
  gallery_name        = "aegis_gallery"
  resource_group_name = azurerm_resource_group.r1.name
}

resource "azurerm_linux_virtual_machine" "vms" {
  for_each = local.az_vms

  name                            = "aegis-demo-${each.value.region_role}-${each.key}-vm"
  resource_group_name             = each.value.rg.name
  location                        = each.value.rg.location
  size                            = each.key == "storage" && var.azure_storage_vm_size != null ? var.azure_storage_vm_size : var.azure_vm_size
  admin_username                  = var.vm_admin_user
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.nics[each.key].id]
  tags                            = merge(local.common_tags, { region_role = each.value.region_role })

  # Existing VM replacement is never permitted by the normal deployment flow;
  # an explicitly reviewed code change is required to lift this guard.
  lifecycle {
    prevent_destroy = true
  }

  admin_ssh_key {
    username   = var.vm_admin_user
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
  }

  # TrustedLaunch требуется Packer-образом (Microsoft теперь по умолчанию
  # генерирует Gen2 Ubuntu 22.04 с TrustedLaunch). Двух флагов ниже достаточно —
  # azurerm 4.x сам пометит VM как TrustedLaunch security type.
  # NB: argument `security_type` НЕ существует в azurerm_linux_virtual_machine,
  # не добавлять.
  secure_boot_enabled = true
  vtpm_enabled        = true

  source_image_id = each.key == "storage" && local.storage_uses_marketplace_image ? null : data.azurerm_shared_image_version.latest.id

  dynamic "source_image_reference" {
    for_each = each.key == "storage" && local.storage_uses_marketplace_image ? [1] : []
    content {
      publisher = "Canonical"
      offer     = "0001-com-ubuntu-server-jammy"
      sku       = "22_04-lts-gen2"
      version   = "latest"
    }
  }
}

resource "azurerm_managed_disk" "disks" {
  for_each             = { for d in local.az_disks_flat : "${d.vm}-${d.disk}" => d }
  name                 = "aegis-demo-${each.value.region_role}-${each.value.vm}-${each.value.disk}-disk"
  location             = each.value.rg.location
  resource_group_name  = each.value.rg.name
  storage_account_type = "Premium_LRS"
  create_option        = "Empty"
  disk_size_gb         = each.value.size
  tags                 = merge(local.common_tags, { region_role = each.value.region_role })

  # Data-bearing disks remain protected even if someone bypasses aegis.ps1 and
  # invokes Terraform directly.
  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_virtual_machine_data_disk_attachment" "atts" {
  for_each           = { for d in local.az_disks_flat : "${d.vm}-${d.disk}" => d }
  managed_disk_id    = azurerm_managed_disk.disks[each.key].id
  virtual_machine_id = azurerm_linux_virtual_machine.vms[each.value.vm].id
  lun                = each.value.lun
  caching            = "ReadWrite"
}
