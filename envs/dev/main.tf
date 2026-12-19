terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "8.4.0"
    }
  }
}

provider "google" {
  project = "fir-chat-dev-261207"
  region  = "asia-northeast1"
}

module "firebase_chat" {
  source             = "../../modules/firebase-chat"
  project_id         = "fir-chat-dev-261207"
  region             = "asia-northeast1"
  notification_email = var.notification_email
  image              = "asia-northeast1-docker.pkg.dev/fir-chat-dev-261207/firebase-chat/firebase-chat:dev-092e526"
}

output "wif_provider_name" {
  value = module.firebase_chat.wif_provider_name
}

variable "notification_email" {
  type      = string
  sensitive = true
}
