resource "aws_sfn_state_machine" "daily_export" {
  name     = local.state_machine
  role_arn = aws_iam_role.step_functions.arn
  type     = "STANDARD"

  definition = jsonencode({
    Comment = "Resolve a PITR-valid UTC day, export DynamoDB incrementally, then run Glue."
    StartAt = "ResolvePeriod"
    States = {
      ResolvePeriod = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke"
        Parameters = {
          FunctionName = aws_lambda_function.period_resolver.arn
          "Payload.$"  = "$"
        }
        ResultSelector = {
          "period.$" = "$.Payload"
        }
        ResultPath = "$.resolved"
        Retry = [
          {
            ErrorEquals     = ["Lambda.ServiceException", "Lambda.SdkClientException", "Lambda.TooManyRequestsException"]
            IntervalSeconds = 2
            BackoffRate     = 2
            MaxAttempts     = 2
          }
        ]
        Next = "StartIncrementalExport"
      }

      StartIncrementalExport = {
        Type     = "Task"
        Resource = "arn:aws:states:::aws-sdk:dynamodb:exportTableToPointInTime"
        Parameters = {
          TableArn        = aws_dynamodb_table.events.arn
          S3Bucket        = aws_s3_bucket.raw.bucket
          S3Prefix        = "exports"
          S3SseAlgorithm  = "AES256"
          ExportType      = "INCREMENTAL_EXPORT"
          ExportFormat    = "DYNAMODB_JSON"
          "ClientToken.$" = "$.resolved.period.client_token"
          IncrementalExportSpecification = {
            "ExportFromTime.$" = "$.resolved.period.start_time"
            "ExportToTime.$"   = "$.resolved.period.end_time"
            ExportViewType     = "NEW_IMAGE"
          }
        }
        ResultSelector = {
          "export_arn.$" = "$.ExportDescription.ExportArn"
        }
        ResultPath = "$.export"
        Retry = [
          {
            ErrorEquals     = ["DynamoDb.InternalServerErrorException", "DynamoDb.LimitExceededException"]
            IntervalSeconds = 5
            BackoffRate     = 2
            MaxAttempts     = 3
          }
        ]
        Next = "InitializePoll"
      }

      InitializePoll = {
        Type       = "Pass"
        Result     = { attempt = 0 }
        ResultPath = "$.poll"
        Next       = "DescribeExport"
      }

      DescribeExport = {
        Type     = "Task"
        Resource = "arn:aws:states:::aws-sdk:dynamodb:describeExport"
        Parameters = {
          "ExportArn.$" = "$.export.export_arn"
        }
        ResultPath = "$.export_description"
        Retry = [
          {
            ErrorEquals     = ["DynamoDb.InternalServerErrorException", "DynamoDb.LimitExceededException"]
            IntervalSeconds = 5
            BackoffRate     = 2
            MaxAttempts     = 3
          }
        ]
        Next = "ExportStatus"
      }

      ExportStatus = {
        Type = "Choice"
        Choices = [
          {
            Variable     = "$.export_description.ExportDescription.ExportStatus"
            StringEquals = "COMPLETED"
            Next         = "RunGlue"
          },
          {
            Variable     = "$.export_description.ExportDescription.ExportStatus"
            StringEquals = "FAILED"
            Next         = "ExportFailed"
          },
          {
            Variable     = "$.export_description.ExportDescription.ExportStatus"
            StringEquals = "IN_PROGRESS"
            Next         = "WaitBeforePoll"
          }
        ]
        Default = "UnexpectedExportStatus"
      }

      WaitBeforePoll = {
        Type    = "Wait"
        Seconds = local.export_poll_interval_seconds
        Next    = "IncrementPoll"
      }

      IncrementPoll = {
        Type = "Pass"
        Parameters = {
          "attempt.$" = "States.MathAdd($.poll.attempt, 1)"
        }
        ResultPath = "$.poll"
        Next       = "PollLimit"
      }

      PollLimit = {
        Type = "Choice"
        Choices = [
          {
            Variable                 = "$.poll.attempt"
            NumericGreaterThanEquals = local.export_max_wait_attempts
            Next                     = "ExportTimedOut"
          }
        ]
        Default = "DescribeExport"
      }

      RunGlue = {
        Type     = "Task"
        Resource = "arn:aws:states:::glue:startJobRun.sync"
        Parameters = {
          JobName = aws_glue_job.events.name
          Arguments = {
            "--export_manifest_uri.$" = "States.Format('s3://{}/{}', $.export_description.ExportDescription.S3Bucket, $.export_description.ExportDescription.ExportManifest)"
            "--target_date.$"         = "$.resolved.period.target_date"
            "--output_path"           = "s3://${aws_s3_bucket.curated.bucket}/data/"
            "--catalog_database"      = aws_glue_catalog_database.events.name
            "--catalog_table"         = aws_glue_catalog_table.events.name
          }
        }
        End = true
      }

      ExportFailed = {
        Type  = "Fail"
        Error = "DynamoDBExportFailed"
        Cause = "DescribeExport returned FAILED; inspect the export failure details."
      }

      ExportTimedOut = {
        Type  = "Fail"
        Error = "DynamoDBExportTimedOut"
        Cause = "The export did not complete before the configured polling limit."
      }

      UnexpectedExportStatus = {
        Type  = "Fail"
        Error = "UnexpectedDynamoDBExportStatus"
        Cause = "DescribeExport returned an unsupported export status."
      }
    }
  })

  tags = local.common_tags

  depends_on = [aws_iam_role_policy.step_functions]
}

resource "aws_scheduler_schedule" "daily_export" {
  name                         = local.scheduler_name
  description                  = "Daily UTC export of the previous completed day."
  schedule_expression          = "cron(15 2 * * ? *)"
  schedule_expression_timezone = "UTC"
  state                        = var.scheduler_enabled ? "ENABLED" : "DISABLED"
  group_name                   = aws_scheduler_schedule_group.daily_export.name

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_sfn_state_machine.daily_export.arn
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({ mode = "scheduled" })
  }
}

resource "aws_scheduler_schedule_group" "daily_export" {
  name = "${local.scheduler_name}-group"
  tags = local.common_tags
}
