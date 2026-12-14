// Authentication related variables
variable "client_cert_path" {
  type    = string
  default = "${env("ARM_CLIENT_CERT_PATH")}"
}
variable "client_id" {
  type    = string
  default = "${env("ARM_CLIENT_ID")}"
}
variable "client_jwt" {
  type      = string
  default   = "${env("ARM_CLIENT_JWT")}"
  sensitive = true
}
variable "client_secret" {
  type      = string
  default   = "${env("ARM_CLIENT_SECRET")}"
  sensitive = true
}
variable "object_id" {
  type    = string
  default = "${env("ARM_OBJECT_ID")}"
}
variable "oidc_request_token" {
  type    = string
  default = ""
}
variable "oidc_request_url" {
  type    = string
  default = ""
}
variable "subscription_id" {
  type    = string
  default = "${env("ARM_SUBSCRIPTION_ID")}"
}
variable "tenant_id" {
  type    = string
  default = "${env("ARM_TENANT_ID")}"
}
variable "use_azure_cli_auth" {
  type    = bool
  default = false
}

// Azure environment related variables
variable "allowed_inbound_ip_addresses" {
  type    = list(string)
  default = []
}
variable "azure_tags" {
  type    = map(string)
  default = {}
}
variable "build_resource_group_name" {
  type    = string
  default = "${env("BUILD_RG_NAME")}"
}
variable "gallery_image_name" {
  type    = string
  default = "${env("GALLERY_IMAGE_NAME")}"
}
variable "gallery_image_version" {
  type    = string
  default = "${env("GALLERY_IMAGE_VERSION")}"
}
variable "gallery_name" {
  type    = string
  default = "${env("GALLERY_NAME")}"
}
variable "gallery_resource_group_name" {
  type    = string
  default = "${env("GALLERY_RG_NAME")}"
}
variable "gallery_storage_account_type" {
  type    = string
  default = "${env("GALLERY_STORAGE_ACCOUNT_TYPE")}"
}
variable "image_os_type" {
  type    = string
  default = "Linux"
}
variable "location" {
  type    = string
  default = ""
}
variable "managed_image_name" {
  type    = string
  default = ""
}
variable "managed_image_resource_group_name" {
  type    = string
  default = "${env("ARM_RESOURCE_GROUP")}"
}
variable "managed_image_storage_account_type" {
  type    = string
  default = "Premium_LRS"
}
variable "private_virtual_network_with_public_ip" {
  type    = bool
  default = false
}
variable "os_disk_size_gb" {
  type    = number
  default = null
}
variable "source_image_version" {
  type    = string
  default = "latest"
}
variable "ssh_clear_authorized_keys" {
  type    = bool
  default = true
}
variable "temp_resource_group_name" {
  type    = string
  default = "${env("TEMP_RESOURCE_GROUP_NAME")}"
}
variable "virtual_network_name" {
  type    = string
  default = "${env("VNET_NAME")}"
}
variable "virtual_network_resource_group_name" {
  type    = string
  default = "${env("VNET_RESOURCE_GROUP")}"
}
variable "virtual_network_subnet_name" {
  type    = string
  default = "${env("VNET_SUBNET")}"
}
variable "vm_size" {
  type    = string
  default = "Standard_D4s_v4"
}
variable "winrm_username" { // The username used to connect to the VM via WinRM
  type    = string          // Also applies to the username used to create the VM
  default = "packer"
}

// Image related variables
variable "apt_snapshot_timestamp" {
  type    = string
  default = ""
}
variable "helper_script_folder" {
  type    = string
  default = "/imagegeneration/helpers"
}
variable "image_folder" {
  type    = string
  default = "/imagegeneration"
}
variable "image_os" {
  type    = string
  default = ""
}
variable "image_version" {
  type    = string
  default = "dev"
}
variable "imagedata_file" {
  type    = string
  default = "/imagegeneration/imagedata.json"
}
variable "installer_script_folder" {
  type    = string
  default = "/imagegeneration/installers"
}
variable "install_password" {
  type      = string
  default   = ""
  sensitive = true
}
variable "install_user" {
  type    = string
  default = "installer"
}

# RaaS: 烘进镜像的 actions-runner 版本。
# 必须与 RaaS 编排器配置里的 runner.version 一致 —— 不一致的话开机时
# cloud-init 会重新下载覆盖,烘进来省下的 25 秒就白费了。
#
# runner 不自更新(JIT 配置 DisableUpdate=True),GitHub 到期后它连得上、注册得上,
# 却再也收不到作业(2026-11-05 2.336.0 到期,全线停约 9 小时)。改版本前先查
# `gh api repos/<o>/<r>/actions/runners/deprecations/<ver>`,runtime_deprecates_at
# 为 null 才算安全。
variable "raas_runner_version" {
  type    = string
  default = "2.338.2"
}

# RaaS BuildKit 后端。后端与 runner **共用这个镜像**:Glance 是 raw + Nova
# images_type=rbd,开机是 COW 克隆,100 GiB 零复制(2026-08-29 实测比 3.5 GiB
# 的云镜像还快 5 秒到 ACTIVE),而自建一个最小镜像换来的是永远自己维护一条
# 流水线。
variable "raas_buildkit_image" {
  type    = string
  default = "harbor.tue.jp/cache-dockerhub/moby/buildkit:v0.27.0"
}

# agent 由 openstack-raas 的 CI(.github/workflows/agent-image.yml)推到 Harbor:
#   harbor.tue.jp/fivetime/raas-bkagent:<git describe>
# 取 main 上最近一次 agent 改动推出的那个 tag。
# **没有默认值**:装错版本比装不上更难查 —— 机器一切正常,只是行为对不上代码。
variable "raas_bkagent_image" {
  type = string
}

# tls-redirect 的 deb 在本机的路径,**没有默认值**。取法:
#   gh release download v0.2.1 -R fivetime/tls-redirect -p '*amd64.deb'
# 换版本时两个值一起改,校验值对不上构建就失败。
variable "raas_tls_redirect_deb" {
  type = string
}

variable "raas_tls_redirect_sha256" {
  type    = string
  default = "70535bb8265b7ecea7dba1f7c3dd47ba43d2bbd35df471dfb7096d7abef898ad"
}

// Cloud provider selection
variable "cloud_provider" {
  type    = string
  default = "azure"

  validation {
    condition     = contains(["azure", "aws"], var.cloud_provider)
    error_message = "Cloud provider must be either 'azure' or 'aws'."
  }
}

// AWS environment related variables
variable "aws_region" {
  type    = string
  default = ""
}
variable "aws_instance_type" {
  type    = string
  default = "m6i.xlarge"
}
variable "aws_ssh_username" {
  type    = string
  default = "ubuntu"
}
variable "aws_ami_name" {
  type    = string
  default = ""
}
variable "aws_source_ami_owner" {
  type    = string
  default = "099720109477"
}
variable "aws_source_ami_name_filter" {
  type    = string
  default = ""
}
variable "aws_vpc_id" {
  type    = string
  default = ""
}
variable "aws_subnet_id" {
  type    = string
  default = ""
}
variable "aws_security_group_id" {
  type    = string
  default = ""
}
variable "aws_ami_tags" {
  type    = map(string)
  default = {}
}
