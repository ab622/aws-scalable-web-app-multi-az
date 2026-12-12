"""CloudPulse — Stateless Service Health & Incident Status Web Application.

Designed for deployment on private Amazon EC2 instances behind an Application Load
Balancer with Auto Scaling, Amazon RDS for PostgreSQL Multi-AZ, and CloudFront/S3
static asset delivery.
"""

from __future__ import annotations

import os
import socket
import time
import urllib.error
import urllib.request
from functools import lru_cache
from typing import Any

from flask import Flask, Response, jsonify, request

from db import Database

START_TIME = time.monotonic()
ALLOWED_SEVERITIES = {"minor", "major", "critical"}


@lru_cache(maxsize=1)
def fetch_ec2_metadata() -> dict[str, str]:
    """Query EC2 Instance Metadata Service v2 (IMDSv2) with fast local fallback."""
    if os.getenv("DISABLE_IMDS", "false").lower() == "true":
        return {"instance_id": "local-dev", "availability_zone": "local-az"}

    try:
        token_req = urllib.request.Request(
            "http://169.254.169.254/latest/api/token",
            method="PUT",
            headers={"X-aws-ec2-metadata-token-ttl-seconds": "21600"},
        )
        with urllib.request.urlopen(token_req, timeout=0.35) as resp:
            token = resp.read().decode("utf-8")

        def _get(path: str) -> str:
            req = urllib.request.Request(
                f"http://169.254.169.254/latest/meta-data/{path}",
                headers={"X-aws-ec2-metadata-token": token},
            )
            with urllib.request.urlopen(req, timeout=0.35) as r:
                return r.read().decode("utf-8")

        return {
            "instance_id": _get("instance-id"),
            "availability_zone": _get("placement/availability-zone"),
        }
    except (urllib.error.URLError, TimeoutError, OSError):
        return {"instance_id": "local-dev", "availability_zone": "local-az"}


def create_app(database: Database | None = None) -> Flask:
    """Application factory supporting isolated test instances."""
    flask_app = Flask(__name__, static_folder="static", static_url_path="/static")
    db = database or Database()
    static_cdn = os.getenv("STATIC_CDN_URL", "").rstrip("/")
    app_env = os.getenv("APP_ENV", "dev")

    def _asset_url(filename: str) -> str:
        if static_cdn:
            return f"{static_cdn}/{filename}"
        return f"/static/{filename}"

    @flask_app.get("/health")
    def health() -> tuple[Response, int]:
        """Dedicated ALB target-group health endpoint."""
        meta = fetch_ec2_metadata()
        try:
            db_ok = db.ping()
        except Exception as exc:
            return (
                jsonify(
                    {
                        "status": "degraded",
                        "database": f"unreachable ({type(exc).__name__})",
                        "hostname": socket.gethostname(),
                        **meta,
                    }
                ),
                503,
            )

        return (
            jsonify(
                {
                    "status": "healthy" if db_ok else "degraded",
                    "database": "connected" if db_ok else "error",
                    "environment": app_env,
                    "hostname": socket.gethostname(),
                    "uptime_seconds": round(time.monotonic() - START_TIME, 1),
                    **meta,
                }
            ),
            200 if db_ok else 503,
        )

    @flask_app.get("/api/v1/status")
    def api_status() -> tuple[Response, int]:
        """REST API returning service statuses, recent incidents, and serving node metadata."""
        meta = fetch_ec2_metadata()
        try:
            services = db.get_services()
            incidents = db.get_incidents(limit=10)
            payload: dict[str, Any] = {
                "platform": "CloudPulse",
                "environment": app_env,
                "node": {"hostname": socket.gethostname(), **meta},
                "services": services,
                "incidents": incidents,
            }
            return jsonify(payload), 200
        except Exception as exc:
            flask_app.logger.exception("Failed to read status payload from database")
            return jsonify({"error": "database_unavailable", "detail": type(exc).__name__}), 503

    @flask_app.post("/api/v1/incidents")
    def api_create_incident() -> tuple[Response, int]:
        """Record a new operational incident in RDS Multi-AZ."""
        data = request.get_json(silent=True) or {}
        service_name = str(data.get("service_name", "")).strip()
        severity = str(data.get("severity", "minor")).strip().lower()
        summary = str(data.get("summary", "")).strip()

        if not service_name or len(service_name) > 80:
            return jsonify({"error": "invalid_service_name"}), 400
        if severity not in ALLOWED_SEVERITIES:
            return jsonify({"error": "invalid_severity", "allowed": sorted(ALLOWED_SEVERITIES)}), 400
        if not summary or len(summary) > 500:
            return jsonify({"error": "invalid_summary"}), 400

        try:
            created = db.create_incident(service_name=service_name, severity=severity, summary=summary)
            return jsonify({"incident": created}), 201
        except Exception as exc:
            flask_app.logger.exception("Failed to persist incident")
            return jsonify({"error": "database_unavailable", "detail": type(exc).__name__}), 503

    @flask_app.get("/")
    def index() -> Response:
        """Render the CloudPulse multi-AZ operational status dashboard."""
        meta = fetch_ec2_metadata()
        css_url = _asset_url("styles.css")
        js_url = _asset_url("app.js")
        asset_source = "Amazon CloudFront (OAC -> Private S3)" if static_cdn else "Local Flask Static"

        html = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>CloudPulse | Multi-AZ AWS Status Portal</title>
  <link rel="stylesheet" href="{css_url}">
</head>
<body>
  <div class="container">
    <header class="topbar">
      <div>
        <span class="badge">AWS SOLUTIONS ARCHITECT &middot; MULTI-AZ REFERENCE</span>
        <h1>CloudPulse</h1>
        <p class="subtitle">Stateless EC2 Auto Scaling web portal backed by Amazon RDS PostgreSQL Multi-AZ</p>
      </div>
      <div class="node-pill">
        <span>Served By</span>
        <strong>{socket.gethostname()}</strong>
        <small>{meta["availability_zone"]} &middot; {meta["instance_id"]}</small>
      </div>
    </header>

    <section class="grid" id="services-grid" aria-live="polite">
      <div class="card">Loading live component health...</div>
    </section>

    <section class="panel">
      <div class="panel-head">
        <h2>Log Operational Incident</h2>
        <span class="meta">Persisted to RDS Multi-AZ via Secrets Manager</span>
      </div>
      <form id="incident-form" class="form-row">
        <select id="service_name" required>
          <option value="Edge CDN & WAF">Edge CDN &amp; WAF</option>
          <option value="Compute Auto Scaling">Compute Auto Scaling</option>
          <option value="RDS PostgreSQL Multi-AZ">RDS PostgreSQL Multi-AZ</option>
          <option value="Observability Pipeline">Observability Pipeline</option>
        </select>
        <select id="severity" required>
          <option value="minor">Minor</option>
          <option value="major">Major</option>
          <option value="critical">Critical</option>
        </select>
        <input id="summary" type="text" maxlength="500" placeholder="Describe the incident or failover drill observation..." required>
        <button type="submit">Publish Update</button>
      </form>
      <div id="form-feedback" class="feedback"></div>
    </section>

    <section class="panel">
      <div class="panel-head">
        <h2>Recent Incident Timeline</h2>
        <button id="refresh-btn" type="button" class="ghost">Refresh</button>
      </div>
      <ul id="incidents-list" class="timeline">
        <li class="empty">No incidents recorded yet.</li>
      </ul>
    </section>

    <footer class="footer">
      <span>Static Assets: <strong>{asset_source}</strong></span>
      <span>Environment: <strong>{app_env}</strong> &middot; Access: <strong>SSM Session Manager Only</strong></span>
    </footer>
  </div>
  <script src="{js_url}" defer></script>
</body>
</html>"""
        return Response(html, status=200, mimetype="text/html")

    return flask_app


app = create_app()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "8000")))
