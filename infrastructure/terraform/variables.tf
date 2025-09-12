variable "yc_token" {
  description = "Yandex Cloud OAuth token"
  type        = string
  default = "y0__"
}

variable "yc_cloud_id" {
  description = "Yandex Cloud ID"
  type        = string
  default     = "b1g4u08kmhkhn7n929cv"
}

variable "yc_folder_id" {
  description = "Yandex Cloud Folder ID"
  type        = string
  default     = "b1gsjli4q63fcdrigti2"
}

variable "yc_image_id" {
  description = "Yandex Cloud Image ID"
  type        = string
  default     = "fd8vsghfu10ev5gdatkh"
}

variable "yc_zone" {
  description = "Zone"
  type        = string
  default     = "ru-central1-a"
}

variable "ssh_public_key" {
  description = "SSH public key for VM access"
  type        = string
  default     = "/home/msn/.ssh/id_ed25519.pub"
}
