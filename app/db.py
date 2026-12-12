"""Database abstraction layer for CloudPulse.

Supports Amazon RDS for PostgreSQL (Multi-AZ) with credentials retrieved at runtime
from AWS Secrets Manager (production), as well as SQLite for local development and
automated unit tests without requiring a live AWS account.
"""

from __future__ import annotations

import json
import os
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timezone
from functools import lru_cache
from typing import Any, Generator

DEFAULT_SERVICES = [
    ("Edge CDN & WAF", "operational", "CloudFront OAC + AWS WAFv2 OWASP rules active"),
    ("Compute Auto Scaling", "operational", "Private EC2 AL2023 instances balanced across 2 AZs"),
    ("RDS PostgreSQL Multi-AZ", "operational", "Synchronous standby replication & TLS enabled"),
    ("Observability Pipeline", "operational", "CloudWatch dashboards, alarms & SNS routing healthy"),
]


@lru_cache(maxsize=1)
def _load_rds_secret(secret_arn: str, region: str) -> dict[str, str]:
    """Fetch RDS-managed credentials from AWS Secrets Manager using the EC2 IAM role."""
    import boto3

    client = boto3.client("secretsmanager", region_name=region)
    response = client.get_secret_value(SecretId=secret_arn)
    return json.loads(response["SecretString"])


class Database:
    """Stateless repository supporting PostgreSQL (RDS Multi-AZ) and SQLite (local/test)."""

    def __init__(self) -> None:
        self.backend = os.getenv("DB_BACKEND", "sqlite").lower()
        self.sqlite_path = os.getenv("SQLITE_PATH", "/tmp/cloudpulse.db")
        self.region = os.getenv("AWS_REGION", "us-east-1")
        self.db_host = os.getenv("DB_HOST", "")
        self.db_port = int(os.getenv("DB_PORT", "5432"))
        self.db_name = os.getenv("DB_NAME", "cloudpulsedb")
        self.secret_arn = os.getenv("DB_SECRET_ARN", "")
        self._initialized = False

    @contextmanager
    def connect(self) -> Generator[Any, None, None]:
        if self.backend == "postgres":
            import psycopg2
            from psycopg2.extras import RealDictCursor

            creds = _load_rds_secret(self.secret_arn, self.region)
            conn = psycopg2.connect(
                host=self.db_host,
                port=self.db_port,
                dbname=self.db_name,
                user=creds["username"],
                password=creds["password"],
                sslmode="require",
                connect_timeout=3,
                cursor_factory=RealDictCursor,
            )
            conn.autocommit = True
            try:
                yield conn
            finally:
                conn.close()
        else:
            conn = sqlite3.connect(self.sqlite_path, timeout=5)
            conn.row_factory = sqlite3.Row
            try:
                yield conn
                conn.commit()
            finally:
                conn.close()

    def ensure_schema(self) -> None:
        if self._initialized:
            return

        with self.connect() as conn:
            cur = conn.cursor()
            if self.backend == "postgres":
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS services (
                        id SERIAL PRIMARY KEY,
                        name VARCHAR(80) UNIQUE NOT NULL,
                        status VARCHAR(32) NOT NULL,
                        description TEXT NOT NULL,
                        updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
                    );
                    """
                )
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS incidents (
                        id SERIAL PRIMARY KEY,
                        service_name VARCHAR(80) NOT NULL,
                        severity VARCHAR(24) NOT NULL,
                        summary TEXT NOT NULL,
                        created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
                    );
                    """
                )
                for name, status, desc in DEFAULT_SERVICES:
                    cur.execute(
                        """
                        INSERT INTO services (name, status, description)
                        VALUES (%s, %s, %s)
                        ON CONFLICT (name) DO NOTHING;
                        """,
                        (name, status, desc),
                    )
            else:
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS services (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        name TEXT UNIQUE NOT NULL,
                        status TEXT NOT NULL,
                        description TEXT NOT NULL,
                        updated_at TEXT NOT NULL
                    );
                    """
                )
                cur.execute(
                    """
                    CREATE TABLE IF NOT EXISTS incidents (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        service_name TEXT NOT NULL,
                        severity TEXT NOT NULL,
                        summary TEXT NOT NULL,
                        created_at TEXT NOT NULL
                    );
                    """
                )
                now = datetime.now(timezone.utc).isoformat()
                for name, status, desc in DEFAULT_SERVICES:
                    cur.execute(
                        """
                        INSERT OR IGNORE INTO services (name, status, description, updated_at)
                        VALUES (?, ?, ?, ?);
                        """,
                        (name, status, desc, now),
                    )

        self._initialized = True

    def ping(self) -> bool:
        with self.connect() as conn:
            cur = conn.cursor()
            cur.execute("SELECT 1;")
            return cur.fetchone() is not None

    def get_services(self) -> list[dict[str, Any]]:
        self.ensure_schema()
        with self.connect() as conn:
            cur = conn.cursor()
            cur.execute("SELECT id, name, status, description, updated_at FROM services ORDER BY id ASC;")
            rows = cur.fetchall()
            return [
                {
                    "id": row["id"],
                    "name": row["name"],
                    "status": row["status"],
                    "description": row["description"],
                    "updated_at": str(row["updated_at"]),
                }
                for row in rows
            ]

    def get_incidents(self, limit: int = 10) -> list[dict[str, Any]]:
        self.ensure_schema()
        placeholder = "%s" if self.backend == "postgres" else "?"
        with self.connect() as conn:
            cur = conn.cursor()
            cur.execute(
                f"SELECT id, service_name, severity, summary, created_at "
                f"FROM incidents ORDER BY id DESC LIMIT {placeholder};",
                (limit,),
            )
            rows = cur.fetchall()
            return [
                {
                    "id": row["id"],
                    "service_name": row["service_name"],
                    "severity": row["severity"],
                    "summary": row["summary"],
                    "created_at": str(row["created_at"]),
                }
                for row in rows
            ]

    def create_incident(self, service_name: str, severity: str, summary: str) -> dict[str, Any]:
        self.ensure_schema()
        now = datetime.now(timezone.utc).isoformat()
        with self.connect() as conn:
            cur = conn.cursor()
            if self.backend == "postgres":
                cur.execute(
                    """
                    INSERT INTO incidents (service_name, severity, summary)
                    VALUES (%s, %s, %s)
                    RETURNING id, service_name, severity, summary, created_at;
                    """,
                    (service_name, severity, summary),
                )
                row = cur.fetchone()
                return {
                    "id": row["id"],
                    "service_name": row["service_name"],
                    "severity": row["severity"],
                    "summary": row["summary"],
                    "created_at": str(row["created_at"]),
                }

            cur.execute(
                """
                INSERT INTO incidents (service_name, severity, summary, created_at)
                VALUES (?, ?, ?, ?);
                """,
                (service_name, severity, summary, now),
            )
            incident_id = cur.lastrowid
            return {
                "id": incident_id,
                "service_name": service_name,
                "severity": severity,
                "summary": summary,
                "created_at": now,
            }
