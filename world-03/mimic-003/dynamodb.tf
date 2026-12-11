resource "aws_dynamodb_table" "orders" {
  name         = "${local.name_prefix}-orders"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "order_id"

  attribute {
    name = "order_id"
    type = "S"
  }

  attribute {
    name = "customer_id"
    type = "S"
  }

  attribute {
    name = "order_date"
    type = "S"
  }

  attribute {
    name = "order_day"
    type = "S"
  }

  # 顧客別の注文履歴検索用
  global_secondary_index {
    name            = "customer-index"
    projection_type = "ALL"

    key_schema {
      attribute_name = "customer_id"
      key_type       = "HASH"
    }

    key_schema {
      attribute_name = "order_date"
      key_type       = "RANGE"
    }
  }

  # 日次バッチのデータ抽出用
  global_secondary_index {
    name            = "daily-index"
    projection_type = "ALL"

    key_schema {
      attribute_name = "order_day"
      key_type       = "HASH"
    }
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = local.common_tags
}