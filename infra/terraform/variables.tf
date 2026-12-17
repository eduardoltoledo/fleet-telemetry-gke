variable "project_id" {
  description = "ID do projeto GCP (nunca versionar; vem de terraform.tfvars ou TF_VAR_project_id)."
  type        = string
}

variable "region" {
  description = "Região: São Paulo, pela latência para operações no Brasil e LGPD."
  type        = string
  default     = "southamerica-east1"
}

variable "zone" {
  description = "Zona do cluster zonal e do Cloud SQL."
  type        = string
  default     = "southamerica-east1-a"
}

variable "prefix" {
  description = "Prefixo dos nomes de recursos."
  type        = string
  default     = "fleet"
}

variable "machine_type" {
  description = "Tipo de máquina dos nós."
  type        = string
  default     = "e2-standard-4"
}

variable "node_count" {
  description = "Nós no pool. 2 x e2-standard-4 = 8 vCPU, o teto de cores simultâneos do free trial."
  type        = number
  default     = 2
}

variable "db_tier" {
  description = "Tier do Cloud SQL (mínimo recomendado pelo guia oficial do ThingsBoard: 2 vCPU / 7,5 GB)."
  type        = string
  default     = "db-custom-2-7680"
}

variable "authorized_cidrs" {
  description = "CIDRs com acesso ao endpoint do control plane (IP do Cloud Shell/estação, /32)."
  type        = list(string)
}

variable "db_password" {
  description = "Senha do usuário do banco. Lida do Secret Manager pelo script; não vai para o state (write-only)."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "db_password_version" {
  description = "Incrementar para forçar a rotação da senha (atributos write-only não detectam mudança)."
  type        = number
  default     = 1
}

variable "demo_freeze_start" {
  description = "Início da janela sem upgrades automáticos (RFC3339)."
  type        = string
  default     = "2026-12-16T00:00:00Z"
}

variable "demo_freeze_end" {
  description = "Fim da janela sem upgrades automáticos (RFC3339), para não mexer nos nós durante a demo."
  type        = string
  default     = "2026-12-20T00:00:00Z"
}

variable "labels" {
  description = "Labels aplicadas a todos os recursos (filtro de custo)."
  type        = map(string)
  default = {
    project = "fleet-telemetry-test"
    managed = "terraform"
  }
}
