data "archive_file" "period_resolver" {
  type        = "zip"
  source_file = "${path.module}/period_resolver.py"
  output_path = "${path.module}/.terraform/period_resolver.zip"
}

resource "aws_lambda_function" "period_resolver" {
  function_name    = local.resolver_name
  role             = aws_iam_role.period_resolver.arn
  runtime          = "python3.12"
  handler          = "period_resolver.lambda_handler"
  filename         = data.archive_file.period_resolver.output_path
  source_code_hash = data.archive_file.period_resolver.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.events.name
    }
  }

  tags = local.common_tags

  depends_on = [
    aws_iam_role_policy.period_resolver,
    aws_cloudwatch_log_group.period_resolver,
  ]
}

resource "aws_s3_object" "glue_script" {
  bucket       = aws_s3_bucket.curated.id
  key          = "scripts/glue_etl.py"
  source       = "${path.module}/glue_etl.py"
  source_hash  = filemd5("${path.module}/glue_etl.py")
  content_type = "text/x-python"
  tags         = local.common_tags
}

resource "aws_glue_catalog_database" "events" {
  name = local.catalog_database
  tags = local.common_tags
}

resource "aws_glue_catalog_table" "events" {
  name          = local.catalog_table
  database_name = aws_glue_catalog_database.events.name
  table_type    = "EXTERNAL_TABLE"

  parameters = {
    EXTERNAL              = "TRUE"
    classification        = "parquet"
    "parquet.compression" = "SNAPPY"
  }

  storage_descriptor {
    location      = "s3://${aws_s3_bucket.curated.bucket}/data/"
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"
    compressed    = true

    ser_de_info {
      name                  = "events-parquet-serde"
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
      parameters = {
        "serialization.format" = "1"
      }
    }

    columns {
      name = "customer_id"
      type = "string"
    }

    columns {
      name = "event_key"
      type = "string"
    }

    columns {
      name = "event_timestamp"
      type = "timestamp"
    }

    columns {
      name = "event_id"
      type = "string"
    }

    columns {
      name = "event_type"
      type = "string"
    }
  }

  partition_keys {
    name = "year"
    type = "string"
  }

  partition_keys {
    name = "month"
    type = "string"
  }

  partition_keys {
    name = "day"
    type = "string"
  }
}

resource "aws_glue_job" "events" {
  name              = local.glue_job_name
  role_arn          = aws_iam_role.glue.arn
  glue_version      = "5.0"
  worker_type       = "G.1X"
  number_of_workers = 2
  timeout           = 10
  max_retries       = 0

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.curated.bucket}/${aws_s3_object.glue_script.key}"
  }

  execution_property {
    max_concurrent_runs = 1
  }

  default_arguments = {
    "--job-language"   = "python"
    "--enable-metrics" = "false"
    "--TempDir"        = "s3://${aws_s3_bucket.curated.bucket}/tmp/"
  }

  tags = local.common_tags

  depends_on = [
    aws_iam_role_policy.glue,
    aws_glue_catalog_table.events,
    aws_s3_object.glue_script,
  ]
}

resource "aws_athena_workgroup" "events" {
  name = "${local.prefix}-analytics"
  force_destroy = true

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true
    bytes_scanned_cutoff_per_query     = 1073741824

    result_configuration {
      output_location = "s3://${aws_s3_bucket.athena_results.bucket}/results/"
    }
  }

  tags = local.common_tags
}
