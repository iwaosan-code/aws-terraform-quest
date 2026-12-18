locals {
  prefix = "${var.project_name}-${var.environment}-boss-003"

  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }

  table_name       = "${local.prefix}-events"
  resolver_name    = "${local.prefix}-period-resolver"
  glue_job_name    = "${local.prefix}-daily-etl"
  state_machine    = "${local.prefix}-daily-export"
  scheduler_name   = "${local.prefix}-daily-schedule"
  catalog_database = replace("${local.prefix}_analytics", "-", "_")
  catalog_table    = "events"

  export_poll_interval_seconds = 60
  export_max_wait_attempts     = 120
}

data "aws_caller_identity" "current" {}
