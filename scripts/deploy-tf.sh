#!/usr/bin/env bash
# ==============================================================================
# CloudPulse — Terraform Deployment Script (Modular 5-Layer IaC)
#
# Usage:
#   ./scripts/deploy-tf.sh --env prod --region us-east-1
#   ./scripts/deploy-tf.sh --env dev --region us-east-1 --alert-email ops@example.com
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="$REPO_ROOT/infra/terraform"
ENV_NAME="prod"
REGION="us-east-1"
DOMAIN_NAME=""
HOSTED_ZONE_ID=""
CERT_ARN=""
ALERT_EMAIL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) ENV_NAME="$2"; shift 2 ;;
    --region) REGION="$2"; shift 2 ;;
    --domain) DOMAIN_NAME="$2"; shift 2 ;;
    --hosted-zone) HOSTED_ZONE_ID="$2"; shift 2 ;;
    --cert-arn) CERT_ARN="$2"; shift 2 ;;
    --alert-email) ALERT_EMAIL="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

TF_BIN="terraform"
if ! command -v terraform >/dev/null 2>&1; then
  if command -v tofu >/dev/null 2>&1; then
    TF_BIN="tofu"
  else
    echo "ERROR: terraform (or tofu) is required." >&2
    exit 1
  fi
fi
command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI v2 is required." >&2; exit 1; }

VAR_FILE="$TF_DIR/environments/${ENV_NAME}.tfvars"
[[ -f "$VAR_FILE" ]] || { echo "ERROR: Missing tfvars file $VAR_FILE" >&2; exit 1; }

TF_ARGS=(
  "-var-file=${VAR_FILE}"
  "-var=aws_region=${REGION}"
  "-var=domain_name=${DOMAIN_NAME}"
  "-var=hosted_zone_id=${HOSTED_ZONE_ID}"
  "-var=certificate_arn=${CERT_ARN}"
  "-var=alert_email=${ALERT_EMAIL}"
)

cd "$TF_DIR"

echo "=== [1/5] Initializing Terraform ==="
"$TF_BIN" init -input=false

echo "=== [2/5] Provisioning Network, Database & Static CDN layers first ==="
"$TF_BIN" apply -auto-approve "${TF_ARGS[@]}" \
  -target=module.network \
  -target=module.database \
  -target=module.static_cdn

STATIC_BUCKET="$("$TF_BIN" output -raw static_assets_bucket_name)"
CF_DIST_ID="$("$TF_BIN" output -raw cloudfront_distribution_id)"
CF_DOMAIN="$("$TF_BIN" output -raw cloudfront_domain_name)"

echo "=== [3/5] Uploading static assets & application release bundle to S3 ==="
aws s3 sync "$REPO_ROOT/app/static/" "s3://${STATIC_BUCKET}/" \
  --region "$REGION" \
  --cache-control "public, max-age=86400"

TMP_BUNDLE="$(mktemp /tmp/cloudpulse-app-XXXXXX.tar.gz)"
tar -czf "$TMP_BUNDLE" -C "$REPO_ROOT/app" app.py db.py requirements.txt static/
aws s3 cp "$TMP_BUNDLE" "s3://${STATIC_BUCKET}/releases/app.tar.gz" --region "$REGION"
rm -f "$TMP_BUNDLE"

echo "=== [4/5] Applying full Terraform configuration (WAF, ALB, EC2 ASG, Route 53 & Observability) ==="
"$TF_BIN" apply -auto-approve "${TF_ARGS[@]}"

echo "=== [5/5] Invalidating CloudFront cache ==="
aws cloudfront create-invalidation --distribution-id "$CF_DIST_ID" --paths "/styles.css" "/app.js" >/dev/null

APP_URL="$("$TF_BIN" output -raw application_url)"
DASHBOARD="$("$TF_BIN" output -raw cloudwatch_dashboard_name)"

echo ""
echo "=================================================================="
echo "CloudPulse (${ENV_NAME}) Terraform Deployment Complete"
echo "  Application URL : ${APP_URL}"
echo "  Static CDN URL  : https://${CF_DOMAIN}/styles.css"
echo "  Dashboard       : ${DASHBOARD}"
echo "=================================================================="
