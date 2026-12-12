resource "google_service_account" "firebase_chat_runtime" {
  project      = var.project_id
  account_id   = "firebase-chat-runtime"
  display_name = "firebase-chat Cloud Run runtime"
}
