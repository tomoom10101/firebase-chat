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

# 監視：通知先（メール）
resource "google_monitoring_notification_channel" "email_channel" {
  project      = var.project_id
  display_name = "Email Notification"
  type         = "email"
  labels = {
    email_address = var.notification_email
  }
}

# 監視：5xx エラーのアラート
resource "google_monitoring_alert_policy" "error_alert" {
  project      = var.project_id
  display_name = "Error Rate Alert"
  combiner     = "OR"

  conditions {
    display_name = "5xx errors"
    condition_threshold {
      filter = "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"firebase-chat\" AND metric.type=\"run.googleapis.com/request_count\" AND metric.labels.response_code_class=\"5xx\""
      aggregations {
        alignment_period   = "600s"
        per_series_aligner = "ALIGN_SUM"
      }
      comparison      = "COMPARISON_GT"
      threshold_value = 5
      duration        = "60s"
    }
  }

  notification_channels = [
    google_monitoring_notification_channel.email_channel.id
  ]
}

# 監視：ダッシュボード（アクセス数・エラー数・応答時間）
resource "google_monitoring_dashboard" "firebase_chat_dashboard" {
  project = var.project_id
  dashboard_json = jsonencode({
    displayName = "firebase-chat Dashboard"
    gridLayout = {
      widgets = [
        {
          title = "Request Count"
          xyChart = {
            dataSets = [{
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"firebase-chat\" AND metric.type=\"run.googleapis.com/request_count\""
                }
              }
            }]
          }
        },
        {
          title = "Error Count"
          xyChart = {
            dataSets = [{
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"firebase-chat\" AND metric.type=\"run.googleapis.com/request_count\" AND metric.labels.response_code_class=\"5xx\""
                }
              }
            }]
          }
        },
        {
          title = "Latency"
          xyChart = {
            dataSets = [{
              timeSeriesQuery = {
                timeSeriesFilter = {
                  filter = "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"firebase-chat\" AND metric.type=\"run.googleapis.com/request_latencies\""
                }
              }
            }]
          }
        }
      ]
    }
  })
}

resource "google_project_service" "artifactregistry" {
  project            = var.project_id
  service            = "artifactregistry.googleapis.com"
  disable_on_destroy = false
}

resource "google_artifact_registry_repository" "firebase_chat" {
  project       = var.project_id
  location      = var.region
  repository_id = "firebase-chat"
  format        = "DOCKER"

  depends_on = [google_project_service.artifactregistry]
}

resource "google_artifact_registry_repository_iam_member" "deployer_ar_writer" {
  project    = google_artifact_registry_repository.firebase_chat.project
  location   = google_artifact_registry_repository.firebase_chat.location
  repository = google_artifact_registry_repository.firebase_chat.repository_id
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.github_deployer.email}"
}

# Cloud Run の API を有効にする
resource "google_project_service" "run" {
  project            = var.project_id
  service            = "run.googleapis.com"
  disable_on_destroy = false
}

# Cloud Run 本体（非公開。イメージは発注書から受け取る）
resource "google_cloud_run_v2_service" "firebase_chat" {
  project  = var.project_id
  name     = "firebase-chat"
  location = var.region

  template {
    service_account = google_service_account.firebase_chat_runtime.email

    containers {
      image = var.image

      env {
        name = "ANTHROPIC_API_KEY"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.anthropic_key.secret_id
            version = "latest"
          }
        }
      }
    }
  }

  lifecycle {
    ignore_changes = [
      template[0].containers[0].image,
    ]
  }

  depends_on = [google_project_service.run]
}

# デプロイ係に、Cloud Run を入れ替えてよい許可
resource "google_cloud_run_v2_service_iam_member" "deployer_run_developer" {
  project  = var.project_id
  location = google_cloud_run_v2_service.firebase_chat.location
  name     = google_cloud_run_v2_service.firebase_chat.name
  role     = "roles/run.developer"
  member   = "serviceAccount:${google_service_account.github_deployer.email}"
}

# 実行用 SA に、Firestore を読むだけの許可（plan の確認用）
resource "google_project_iam_member" "runtime_firestore_viewer" {
  project = var.project_id
  role    = "roles/datastore.viewer"
  member  = "serviceAccount:${google_service_account.firebase_chat_runtime.email}"
}
