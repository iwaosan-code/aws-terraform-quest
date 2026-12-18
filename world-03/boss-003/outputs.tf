output "dynamodb_table_name" {
  description = "DynamoDB append-only event table."
  value       = aws_dynamodb_table.events.name
}

output "dynamodb_table_arn" {
  description = "DynamoDB event table ARN."
  value       = aws_dynamodb_table.events.arn
}

output "raw_bucket_name" {
  description = "Bucket for DynamoDB exports before transformation."
  value       = aws_s3_bucket.raw.bucket
}

output "curated_bucket_name" {
  description = "Bucket for Glue scripts and partitioned Parquet data."
  value       = aws_s3_bucket.curated.bucket
}

output "athena_results_bucket_name" {
  description = "Dedicated Athena query-results bucket."
  value       = aws_s3_bucket.athena_results.bucket
}

output "step_functions_state_machine_arn" {
  description = "Standard workflow ARN. Start manually with scheduled or manual input."
  value       = aws_sfn_state_machine.daily_export.arn
}

output "scheduler_name" {
  description = "Daily schedule name; disabled unless scheduler_enabled is true."
  value       = aws_scheduler_schedule.daily_export.name
}

output "scheduler_state" {
  description = "Initial schedule state."
  value       = aws_scheduler_schedule.daily_export.state
}

output "glue_job_name" {
  description = "Glue ETL job name."
  value       = aws_glue_job.events.name
}

output "athena_workgroup_name" {
  description = "Athena workgroup with the dedicated results location."
  value       = aws_athena_workgroup.events.name
}

output "glue_catalog_database" {
  description = "Glue Data Catalog database."
  value       = aws_glue_catalog_database.events.name
}

output "glue_catalog_table" {
  description = "Glue Data Catalog table."
  value       = aws_glue_catalog_table.events.name
}
