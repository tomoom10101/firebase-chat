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
  source     = "../../modules/firebase-chat"
  project_id = "fir-chat-dev-261207"
  region     = "asia-northeast1"
}

output "wif_provider_name" {
  value = module.firebase_chat.wif_provider_name
}
