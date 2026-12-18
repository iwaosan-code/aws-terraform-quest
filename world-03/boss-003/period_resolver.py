import datetime
import os
import uuid

import boto3


UTC = datetime.timezone.utc
DAY = datetime.timedelta(days=1)


def _parse_utc(value, field_name):
    if not isinstance(value, str):
        raise ValueError(f"{field_name} must be an ISO-8601 UTC timestamp")

    timestamp = value[:-1] + "+00:00" if value.endswith("Z") else value
    try:
        parsed = datetime.datetime.fromisoformat(timestamp)
    except ValueError as exc:
        raise ValueError(f"{field_name} must be an ISO-8601 UTC timestamp") from exc

    if parsed.tzinfo is None or parsed.utcoffset() != datetime.timedelta(0):
        raise ValueError(f"{field_name} must include a UTC timezone")

    return parsed.astimezone(UTC)


def _utc_midnight(day):
    return datetime.datetime.combine(day, datetime.time.min, tzinfo=UTC)


def lambda_handler(event, context):
    mode = event.get("mode")

    if mode == "scheduled":
        target_day = datetime.datetime.now(UTC).date() - DAY
        start_time = _utc_midnight(target_day)
        end_time = start_time + DAY
    elif mode == "manual":
        start_time = _parse_utc(event.get("start_time"), "start_time")
        end_time = _parse_utc(event.get("end_time"), "end_time")

        duration = end_time - start_time

        if not datetime.timedelta(minutes=15) <= duration <= DAY:
            raise ValueError(
                "Manual export period must be between 15 minutes and 24 hours"
            )

        if end_time > _utc_midnight(start_time.date()) + DAY:
            raise ValueError(
                "Manual export period must not span multiple UTC days"
            )

        target_day = start_time.date()
    else:
        raise ValueError("mode must be either 'scheduled' or 'manual'")

    table_name = os.environ["TABLE_NAME"]
    backup_response = boto3.client("dynamodb").describe_continuous_backups(
        TableName=table_name
    )
    recovery = (
        backup_response.get("ContinuousBackupsDescription", {})
        .get("PointInTimeRecoveryDescription", {})
    )

    if recovery.get("PointInTimeRecoveryStatus") != "ENABLED":
        raise ValueError("DynamoDB point-in-time recovery is not enabled")

    earliest = recovery.get("EarliestRestorableDateTime")
    latest = recovery.get("LatestRestorableDateTime")
    if earliest is None or latest is None:
        raise ValueError("DynamoDB did not return the available PITR time range")
    if start_time < earliest or end_time > latest:
        raise ValueError(
            "Requested export period is outside the currently available PITR range: "
            f"requested [{start_time.isoformat()}, {end_time.isoformat()}), "
            f"available [{earliest.isoformat()}, {latest.isoformat()}]"
        )

    return {
        "start_time_epoch": start_time.timestamp(),
        "end_time_epoch": end_time.timestamp(),
        "start_time": start_time.isoformat(),
        "end_time": end_time.isoformat(),
        "target_date": target_day.isoformat(),
        "client_token": str(uuid.uuid4()),
    }
