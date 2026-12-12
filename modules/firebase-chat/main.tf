# 1. Secret Manager の API を有効にする
resource "google_project_service" "secretmanager" {
  project            = var.project_id
  service            = "secretmanager.googleapis.com"
  disable_on_destroy = false
}

# 2. 箱（中身は gcloud で入れる）
resource "google_secret_manager_secret" "anthropic_key" {
  project   = var.project_id
  secret_id = "anthropic-api-key"
  replication {
    auto {}
  }
  depends_on = [google_project_service.secretmanager]
}

# 3. Cloud Run 専用の実行用 SA
resource "google_service_account" "firebase_chat_runtime" {
  project      = var.project_id
  account_id   = "firebase-chat-runtime"
  display_name = "firebase-chat Cloud Run runtime"
}

# 4. 実行用 SA に、箱を読む許可
resource "google_secret_manager_secret_iam_member" "runtime_can_read_anthropic_key" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.anthropic_key.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.firebase_chat_runtime.email}"
}
