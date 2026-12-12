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

# 5. github-deployer に、実行用 SA として働く許可
resource "google_service_account_iam_member" "deployer_act_as_firebase_chat_runtime" {
  service_account_id = google_service_account.firebase_chat_runtime.name
  role               = "roles/iam.serviceAccountUser"
  member             = "serviceAccount:${google_service_account.github_deployer.email}"
}

# デプロイ係（GitHub Actions が使う SA）
resource "google_service_account" "github_deployer" {
  project      = var.project_id
  account_id   = "github-deployer"
  display_name = "GitHub Actions Deployer"
}

# 受付のカウンター（Workload Identity のプール）
resource "google_iam_workload_identity_pool" "github" {
  project                   = var.project_id
  workload_identity_pool_id = "github-pool"
}

# 受付のルール（このリポジトリの証明書だけ受け付ける）
resource "google_iam_workload_identity_pool_provider" "github" {
  project                            = var.project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-provider"
  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
  }
  attribute_condition = "attribute.repository == \"tomoom10101/firebase-chat\""
}

# GitHub（このリポジトリ）がデプロイ係になってよい許可
resource "google_service_account_iam_member" "github_wif_deployer" {
  service_account_id = google_service_account.github_deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/tomoom10101/firebase-chat"
}

# 受付の正式名（app.yml の auth に渡す）
output "wif_provider_name" {
  value = google_iam_workload_identity_pool_provider.github.name
}
