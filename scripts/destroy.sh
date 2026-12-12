#!/usr/bin/env bash
# ==============================================================================
# CloudPulse — Safe Reverse-Order Stack Cleanup Script
# Empties versioned S3 static bucket and deletes all 5 CloudFormation layers.
# ==============================================================================
set -euo pipefail

ENV_NAME="${1:-prod}"
REGION="${2:-us-east-1}"
PROJECT_NAME="${3:-cloudpulse}"
PREFIX="${PROJECT_NAME}-${ENV_NAME}"

delete_stack() {
  local stack_name="$1"
  echo "Deleting stack: ${stack_name}..."
  aws cloudformation delete-stack --region "$REGION" --stack-name "$stack_name"
  aws cloudformation wait stack-delete-complete --region "$REGION" --stack-name "$stack_name"
  echo "  Deleted: ${stack_name}"
}

echo "WARNING: This will permanently delete all CloudPulse (${ENV_NAME}) stacks in ${REGION}."
read -r -p "Type '${PREFIX}' to confirm teardown: " CONFIRM
[[ "$CONFIRM" == "$PREFIX" ]] || { echo "Aborted."; exit 1; }

delete_stack "${PREFIX}-05-observability"
delete_stack "${PREFIX}-04-compute-and-alb"

STATIC_BUCKET="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-03-static-cdn" \
  --query "Stacks[0].Outputs[?OutputKey=='StaticAssetsBucketName'].OutputValue" --output text 2>/dev/null || true)"
if [[ -n "$STATIC_BUCKET" && "$STATIC_BUCKET" != "None" ]]; then
  echo "Emptying versioned S3 bucket: ${STATIC_BUCKET}..."
  aws s3 rm "s3://${STATIC_BUCKET}" --recursive --region "$REGION" || true
  aws s3api list-object-versions --bucket "$STATIC_BUCKET" --region "$REGION" \
    --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}' --output json > /tmp/s3-versions.json
  python3 - <<PY
import json, subprocess
data = json.load(open('/tmp/s3-versions.json'))
objs = [o for o in (data.get('Objects') or []) if o.get('Key')]
if objs:
    subprocess.run(['aws', 's3api', 'delete-objects', '--bucket', '${STATIC_BUCKET}', '--region', '${REGION}', '--delete', json.dumps({'Objects': objs})], check=True)
PY
  rm -f /tmp/s3-versions.json
fi

delete_stack "${PREFIX}-03-static-cdn"
delete_stack "${PREFIX}-02-database"
delete_stack "${PREFIX}-01-network"

echo "Cleanup complete. Verify AWS Billing Console for zero active billable resources."
