# Private Service Access: Cloud SQL ganha IP dentro da VPC, sem IP público.
resource "google_compute_global_address" "psa" {
  name          = "${var.prefix}-psa"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 16
  network       = google_compute_network.vpc.id
}

resource "google_service_networking_connection" "psa" {
  network                 = google_compute_network.vpc.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [google_compute_global_address.psa.name]
}

resource "google_sql_database_instance" "tb" {
  name                = "${var.prefix}-pg"
  region              = var.region
  database_version    = "POSTGRES_16"
  deletion_protection = false # ambiente de teste

  settings {
    edition           = "ENTERPRISE" # tiers custom só existem na edição Enterprise
    tier              = var.db_tier
    availability_type = "ZONAL"
    disk_type         = "PD_SSD"
    disk_size         = 20
    disk_autoresize   = true

    location_preference {
      zone = var.zone
    }

    ip_configuration {
      ipv4_enabled    = false
      private_network = google_compute_network.vpc.id
      ssl_mode        = "ENCRYPTED_ONLY" # clientes usam sslmode=require
    }

    backup_configuration {
      enabled                        = true
      point_in_time_recovery_enabled = true
      start_time                     = "05:00"
    }

    insights_config {
      query_insights_enabled = true
    }
  }

  depends_on = [google_service_networking_connection.psa]
}

resource "google_sql_database" "thingsboard" {
  name     = "thingsboard"
  instance = google_sql_database_instance.tb.name
}

resource "google_sql_user" "thingsboard" {
  name     = "thingsboard"
  instance = google_sql_database_instance.tb.name

  # Write-only: a senha não é gravada no state.
  password_wo         = var.db_password
  password_wo_version = var.db_password_version
}
