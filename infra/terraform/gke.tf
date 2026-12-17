resource "google_container_cluster" "this" {
  name     = "${var.prefix}-gke"
  location = var.zone # zonal: free tier cobre a taxa de gestão de 1 cluster zonal

  network    = google_compute_network.vpc.id
  subnetwork = google_compute_subnetwork.gke.id

  # Pool padrão removido; o pool gerenciado abaixo tem SA e hardening próprios.
  remove_default_node_pool = true
  initial_node_count       = 1
  deletion_protection      = false # ambiente de teste: precisa ser destruível

  networking_mode   = "VPC_NATIVE"
  datapath_provider = "ADVANCED_DATAPATH" # Dataplane V2: aplica NetworkPolicy

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  private_cluster_config {
    enable_private_nodes    = true  # nós sem IP público
    enable_private_endpoint = false # control plane com endpoint público, restrito abaixo
  }

  master_authorized_networks_config {
    dynamic "cidr_blocks" {
      for_each = var.authorized_cidrs
      content {
        cidr_block   = cidr_blocks.value
        display_name = "operador-${cidr_blocks.key}"
      }
    }
  }

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  release_channel {
    channel = "REGULAR"
  }

  # Sem upgrade de versão ou de nó durante a janela da demo.
  maintenance_policy {
    daily_maintenance_window {
      start_time = "06:00"
    }
    maintenance_exclusion {
      exclusion_name = "demo-freeze"
      start_time     = var.demo_freeze_start
      end_time       = var.demo_freeze_end
      exclusion_options {
        scope = "NO_MINOR_OR_NODE_UPGRADES"
      }
    }
  }

  addons_config {
    http_load_balancing {
      disabled = false # necessário para GKE Ingress
    }
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
    managed_prometheus {
      enabled = false # usamos kube-prometheus-stack no cluster
    }
  }
}

resource "google_container_node_pool" "main" {
  name       = "main"
  location   = var.zone
  cluster    = google_container_cluster.this.name
  node_count = var.node_count

  node_config {
    machine_type    = var.machine_type
    image_type      = "COS_CONTAINERD"
    disk_type       = "pd-balanced"
    disk_size_gb    = 50
    service_account = google_service_account.nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]

    labels = {
      role = "main" # nodeSelector dos manifests oficiais do ThingsBoard
    }

    metadata = {
      disable-legacy-endpoints = "true"
    }

    shielded_instance_config {
      enable_secure_boot          = true
      enable_integrity_monitoring = true
    }

    workload_metadata_config {
      mode = "GKE_METADATA" # pods não usam a identidade do nó
    }
  }

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  # Free trial: teto de 8 cores simultâneos. Surge criaria um 3º nó e falharia.
  upgrade_settings {
    max_surge       = 0
    max_unavailable = 1
  }

  depends_on = [google_project_iam_member.nodes]
}
