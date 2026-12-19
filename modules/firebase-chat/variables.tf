variable "project_id" {
  type = string
}

variable "region" {
  type = string
}

variable "notification_email" {
  type      = string
  sensitive = true
}

variable "image" {
  type = string
}
