output "cluster_name" {
  value = google_container_cluster.this.name
}

output "zone" {
  value = var.zone
}

output "db_private_ip" {
  value = google_sql_database_instance.tb.private_ip_address
}

output "tb_ip_name" {
  value = google_compute_global_address.tb.name
}

output "tb_ip_address" {
  value = google_compute_global_address.tb.address
}

output "armor_policy_name" {
  value = google_compute_security_policy.tb.name
}

output "psa_cidr" {
  description = "Faixa privada do Cloud SQL (usada na NetworkPolicy de egress)."
  value       = "${google_compute_global_address.psa.address}/${google_compute_global_address.psa.prefix_length}"
}
