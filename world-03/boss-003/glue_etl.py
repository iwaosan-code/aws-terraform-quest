import json
import logging
import sys
from urllib.parse import urlparse

import boto3
from botocore.exceptions import ClientError
from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from pyspark.sql import functions as F
from pyspark.sql import types as T


LOGGER = logging.getLogger(__name__)
LOGGER.setLevel(logging.INFO)

ATTRIBUTE_SCHEMA = T.StructType(
    [
        T.StructField("S", T.StringType(), True),
        T.StructField("N", T.StringType(), True),
        T.StructField("BOOL", T.BooleanType(), True),
    ]
)

EXPORT_SCHEMA = T.StructType(
    [
        T.StructField(
            "NewImage",
            T.StructType(
                [
                    T.StructField(name, ATTRIBUTE_SCHEMA, True)
                    for name in (
                        "customer_id",
                        "event_key",
                        "event_timestamp",
                        "event_id",
                        "event_type",
                    )
                ]
            ),
            True,
        )
    ]
)

OUTPUT_COLUMNS = [
    ("customer_id", "string"),
    ("event_key", "string"),
    ("event_timestamp", "timestamp"),
    ("event_id", "string"),
    ("event_type", "string"),
]

PARQUET_INPUT_FORMAT = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
PARQUET_OUTPUT_FORMAT = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"
PARQUET_SERDE = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"


def _read_json_object(s3_client, uri):
    parsed = urlparse(uri)
    if parsed.scheme != "s3" or not parsed.netloc or not parsed.path.lstrip("/"):
        raise ValueError(f"Expected an S3 object URI, received: {uri}")

    response = s3_client.get_object(
        Bucket=parsed.netloc,
        Key=parsed.path.lstrip("/"),
    )
    return json.loads(response["Body"].read())


def _listed_data_files(s3_client, summary_uri):
    summary = _read_json_object(s3_client, summary_uri)
    bucket = urlparse(summary_uri).netloc
    manifest_key = summary.get("manifestFilesS3Key")
    if not manifest_key:
        raise ValueError("DynamoDB summary manifest has no manifestFilesS3Key")
    if summary.get("s3Bucket") != bucket:
        raise ValueError("Summary manifest bucket does not match the export manifest URI")

    response = s3_client.get_object(Bucket=bucket, Key=manifest_key)
    manifest_text = response["Body"].read().decode("utf-8")
    data_keys = []
    for line_number, line in enumerate(manifest_text.splitlines(), start=1):
        if not line.strip():
            continue
        try:
            entry = json.loads(line)
        except json.JSONDecodeError as exc:
            raise ValueError(
                f"Invalid JSON in DynamoDB files manifest at line {line_number}"
            ) from exc

        data_key = entry.get("dataFileS3Key")
        if not data_key:
            raise ValueError(
                f"DynamoDB files manifest line {line_number} has no dataFileS3Key"
            )
        data_keys.append(f"s3://{bucket}/{data_key}")

    return data_keys, int(summary["itemCount"])


def _attribute_value(column_name):
    attribute = F.col(f"NewImage.{column_name}")
    return F.coalesce(
        attribute.getField("S"),
        attribute.getField("N"),
        attribute.getField("BOOL").cast("string"),
    )


def _delete_current_objects(s3_client, bucket, prefix):
    paginator = s3_client.get_paginator("list_objects_v2")
    for page in paginator.paginate(Bucket=bucket, Prefix=prefix):
        objects = [{"Key": item["Key"]} for item in page.get("Contents", [])]
        for offset in range(0, len(objects), 1000):
            batch = objects[offset : offset + 1000]
            if batch:
                result = s3_client.delete_objects(
                    Bucket=bucket,
                    Delete={"Objects": batch, "Quiet": True},
                )
                errors = result.get("Errors", [])
                if errors:
                    raise RuntimeError(
                        f"Failed to clear target partition objects: {errors}"
                    )


def _partition_input(target_date, output_location):
    year, month, day = target_date.split("-")
    location = f"{output_location}year={year}/month={month}/day={day}/"
    return {
        "Values": [year, month, day],
        "StorageDescriptor": {
            "Columns": [
                {"Name": name, "Type": data_type}
                for name, data_type in OUTPUT_COLUMNS
            ],
            "Location": location,
            "InputFormat": PARQUET_INPUT_FORMAT,
            "OutputFormat": PARQUET_OUTPUT_FORMAT,
            "SerdeInfo": {
                "SerializationLibrary": PARQUET_SERDE,
                "Parameters": {"serialization.format": "1"},
            },
            "Compressed": True,
            "StoredAsSubDirectories": False,
        },
        "Parameters": {"classification": "parquet"},
    }


def _register_partition(glue_client, database, table, partition):
    values = partition["Values"]
    try:
        glue_client.get_partition(
            DatabaseName=database,
            TableName=table,
            PartitionValues=values,
        )
    except ClientError as exc:
        if exc.response.get("Error", {}).get("Code") != "EntityNotFoundException":
            raise
        glue_client.create_partition(
            DatabaseName=database,
            TableName=table,
            PartitionInput=partition,
        )
        return

    glue_client.update_partition(
        DatabaseName=database,
        TableName=table,
        PartitionValueList=values,
        PartitionInput=partition,
    )


def main():
    args = getResolvedOptions(
        sys.argv,
        [
            "JOB_NAME",
            "export_manifest_uri",
            "target_date",
            "output_path",
            "catalog_database",
            "catalog_table",
        ],
    )
    target_date = args["target_date"]
    year, month, day = target_date.split("-")
    output_path = args["output_path"].rstrip("/") + "/"
    parsed_output = urlparse(output_path)
    if parsed_output.scheme != "s3" or not parsed_output.netloc:
        raise ValueError("output_path must be an S3 URI")

    s3_client = boto3.client("s3")
    data_files, expected_count = _listed_data_files(s3_client, args["export_manifest_uri"])

    spark_context = SparkContext.getOrCreate()
    glue_context = GlueContext(spark_context)
    spark = glue_context.spark_session
    spark.conf.set("spark.sql.session.timeZone", "UTC")
    job = Job(glue_context)
    job.init(args["JOB_NAME"], args)

    if data_files:
        exported = spark.read.schema(EXPORT_SCHEMA).json(data_files)
        events = exported.filter(F.col("NewImage").isNotNull()).select(
            _attribute_value("customer_id").alias("customer_id"),
            _attribute_value("event_key").alias("event_key"),
            _attribute_value("event_timestamp").alias("event_timestamp_raw"),
            _attribute_value("event_id").alias("event_id"),
            _attribute_value("event_type").alias("event_type"),
        )
        events = events.withColumn(
            "event_timestamp", F.to_timestamp("event_timestamp_raw")
        ).drop("event_timestamp_raw")

        invalid = events.filter(
            F.col("customer_id").isNull()
            | F.col("event_key").isNull()
            | F.col("event_timestamp").isNull()
            | F.col("event_id").isNull()
            | F.col("event_type").isNull()
        )
        if invalid.limit(1).count():
            raise ValueError(
                "A NEW_IMAGE record is missing a required string attribute or "
                "has an invalid event_timestamp"
            )

        mismatched_day = events.filter(
            F.date_format("event_timestamp", "yyyy-MM-dd") != target_date
        )
        if mismatched_day.limit(1).count():
            raise ValueError(
                "An event_timestamp date differs from the requested UTC target date"
            )

        events = (
            events.withColumn("year", F.lit(year))
            .withColumn("month", F.lit(month))
            .withColumn("day", F.lit(day))
            .select(
                "customer_id",
                "event_key",
                "event_timestamp",
                "event_id",
                "event_type",
                "year",
                "month",
                "day",
            )
        )
        row_count = events.count()
    else:
        events = spark.createDataFrame(
            [],
            T.StructType(
                [
                    T.StructField(name, T.StringType(), True)
                    for name in ("customer_id", "event_key")
                ]
                + [
                    T.StructField("event_timestamp", T.TimestampType(), True),
                    T.StructField("event_id", T.StringType(), True),
                    T.StructField("event_type", T.StringType(), True),
                    T.StructField("year", T.StringType(), True),
                    T.StructField("month", T.StringType(), True),
                    T.StructField("day", T.StringType(), True),
                ]
            ),
        )
        row_count = 0

    if row_count != expected_count:
        raise ValueError(
            f"Record count mismatch: expected={expected_count}, "
            f"actual={row_count}"
        )

    partition_prefix = (
        f"{parsed_output.path.lstrip('/')}"
        f"year={year}/month={month}/day={day}/"
    )
    _delete_current_objects(s3_client, parsed_output.netloc, partition_prefix)

    if row_count:
        (
            events.write.mode("append")
            .option("compression", "snappy")
            .partitionBy("year", "month", "day")
            .parquet(output_path)
        )
        _register_partition(
            boto3.client("glue"),
            args["catalog_database"],
            args["catalog_table"],
            _partition_input(target_date, output_path),
        )

    LOGGER.info(
        "Rebuilt UTC target date %s from %d manifest-listed records",
        target_date,
        row_count,
    )
    job.commit()


if __name__ == "__main__":
    main()
