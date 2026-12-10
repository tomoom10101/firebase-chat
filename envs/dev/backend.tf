terraform {
  backend "gcs" {
    bucket = "fir-chat-dev-261207-tfstate"
    prefix = "terraform/state"
  }
}
