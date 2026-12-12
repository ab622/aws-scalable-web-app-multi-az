#!/usr/bin/env bash
# ==============================================================================
# CloudPulse — Safe Terraform Teardown Script
# Empties versioned S3 static bucket and destroys all Terraform-managed resources.
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="$REPO_ROOT/infra/terraform"
ENV_NAME="${1:-prod}"
REGION="${2:-us-east-1}"

TF_BIN="terraform"
if ! command -v terraform >/dev/null 2>&1; then
  if command -v tofu >/dev/null 2>&1; then
    TF_BIN="tofu"
  else
    echo "ERROR: terraform (or tofu) is required." >&2
    exit 1
  fi
fi

VAR_FILE="$TF_DIR/environments/${ENV_NAME}.tfvars"
[[ -f "$VAR_FILE" ]] || { echo "ERROR: Missing tfvars file $VAR_FILE" >&2; exit 1; }

echo "WARNING: This will permanently destroy all Terraform-managed CloudPulse (${ENV_NAME}) resources in ${REGION}."
read -r -p "Type 'cloudpulse-${ENV_NAME}' to confirm teardown: " CONFIRM
[[ "$CONFIRM" == "cloudpulse-${ENV_NAME}" ]] || { echo "Aborted."; exit 1; }

cd "$TF_DIR"

STATIC_BUCKET="$("$TF_BIN" output -raw static_assets_bucket_name 2>/dev/null || true)"
if [[ -n "$STATIC_BUCKET" ]] && command -v aws >/dev/null 2>&1; then
  echo "Emptying versioned S3 bucket: ${STATIC_BUCKET}..."
  aws s3 rm "s3://${STATIC_BUCKET}" --recursive --region "$REGION" || true
  aws s3api list-object-versions --bucket "$STATIC_BUCKET" --region "$REGION" \
    --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}' --output json > /tmp/s3-tf-versions.json
  python3 - <<PY
import json, subprocess
data = json.load(open('/tmp/s3-tf-versions.json'))
objs = [o for o in (data.get('Objects') or []) if o.get('Key')]
if objs:
    subprocess.run(['aws', 's3api', 'delete-objects', '--bucket', '${STATIC_BUCKET}', '--region', '${REGION}', '--delete', json.dumps({'Objects': objs})], check=True)
PY
  rm -f /tmp/s3-tf-versions.json
fi

"$TF_BIN" destroy -auto-approve \
  -var-file="$VAR_FILE" \
  -var="aws_region=${REGION}"

echo "Terraform cleanup complete. Verify AWS Billing Console for zero active billable resources."
