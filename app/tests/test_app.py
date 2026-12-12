"""Automated unit tests for the CloudPulse Flask application."""

from __future__ import annotations

import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

os.environ["DISABLE_IMDS"] = "true"
os.environ["DB_BACKEND"] = "sqlite"

from app import create_app  # noqa: E402
from db import Database  # noqa: E402


class CloudPulseAppTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.NamedTemporaryFile(suffix=".db", delete=False)
        self.tmp.close()
        os.environ["SQLITE_PATH"] = self.tmp.name
        os.environ["STATIC_CDN_URL"] = "https://d111111abcdef8.cloudfront.net"
        self.db = Database()
        self.app = create_app(database=self.db)
        self.client = self.app.test_client()

    def tearDown(self) -> None:
        os.unlink(self.tmp.name)

    def test_health_endpoint_returns_200(self) -> None:
        resp = self.client.get("/health")
        self.assertEqual(resp.status_code, 200)
        body = resp.get_json()
        self.assertEqual(body["status"], "healthy")
        self.assertEqual(body["database"], "connected")
        self.assertIn("availability_zone", body)

    def test_homepage_references_cloudfront_static_assets(self) -> None:
        resp = self.client.get("/")
        self.assertEqual(resp.status_code, 200)
        html = resp.get_data(as_text=True)
        self.assertIn("https://d111111abcdef8.cloudfront.net/styles.css", html)
        self.assertIn("https://d111111abcdef8.cloudfront.net/app.js", html)

    def test_api_status_returns_seeded_services(self) -> None:
        resp = self.client.get("/api/v1/status")
        self.assertEqual(resp.status_code, 200)
        body = resp.get_json()
        self.assertEqual(body["platform"], "CloudPulse")
        self.assertEqual(len(body["services"]), 4)
        self.assertEqual(body["incidents"], [])

    def test_create_and_retrieve_incident(self) -> None:
        create_resp = self.client.post(
            "/api/v1/incidents",
            json={
                "service_name": "RDS PostgreSQL Multi-AZ",
                "severity": "minor",
                "summary": "Verified automatic Multi-AZ failover completed in 48 seconds.",
            },
        )
        self.assertEqual(create_resp.status_code, 201)
        created = create_resp.get_json()["incident"]
        self.assertEqual(created["severity"], "minor")

        status_resp = self.client.get("/api/v1/status")
        incidents = status_resp.get_json()["incidents"]
        self.assertEqual(len(incidents), 1)
        self.assertIn("48 seconds", incidents[0]["summary"])

    def test_incident_validation_rejects_bad_severity(self) -> None:
        resp = self.client.post(
            "/api/v1/incidents",
            json={
                "service_name": "Edge CDN & WAF",
                "severity": "invalid-level",
                "summary": "Should fail validation.",
            },
        )
        self.assertEqual(resp.status_code, 400)
        self.assertEqual(resp.get_json()["error"], "invalid_severity")


if __name__ == "__main__":
    unittest.main()
