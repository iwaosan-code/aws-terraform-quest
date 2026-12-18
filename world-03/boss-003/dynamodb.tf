resource "aws_dynamodb_table" "events" {
  name         = local.table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "customer_id"
  range_key    = "event_key"

  attribute {
    name = "customer_id"
    type = "S"
  }

  attribute {
    name = "event_key"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = local.common_tags
}
