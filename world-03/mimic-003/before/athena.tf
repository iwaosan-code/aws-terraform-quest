resource "aws_athena_workgroup" "orders" {
  name = "${local.name_prefix}-orders"

  configuration {
    enforce_workgroup_configuration = false
    publish_cloudwatch_metrics_enabled = false

    result_configuration {
      output_location = "s3://${aws_s3_bucket.orders.bucket}/results/"
    }
  }

  tags = local.common_tags
}

resource "aws_glue_catalog_database" "orders" {
  name = "${var.project_name}_${var.environment}_orders"
}

resource "aws_glue_catalog_table" "orders" {
  name          = "orders"
  database_name = aws_glue_catalog_database.orders.name
  table_type    = "EXTERNAL_TABLE"

  storage_descriptor {
    location      = "s3://${aws_s3_bucket.orders.bucket}/data/"
    input_format  = "org.apache.hadoop.mapred.TextInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"

    ser_de_info {
      serialization_library = "org.openx.data.jsonserde.JsonSerDe"
    }

    columns {
      name = "order_id"
      type = "string"
    }

    columns {
      name = "customer_id"
      type = "string"
    }

    columns {
      name = "order_date"
      type = "string"
    }

    columns {
      name = "amount"
      type = "double"
    }
  }
}