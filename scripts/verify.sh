#!/usr/bin/env bash
# ==============================================================================
# CloudPulse — Post-Deployment Smoke & Security Verification Script
# ==============================================================================
set -euo pipefail

ENV_NAME="${1:-prod}"
REGION="${2:-us-east-1}"
PROJECT_NAME="${3:-cloudpulse}"
PREFIX="${PROJECT_NAME}-${ENV_NAME}"

APP_URL="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-04-compute-and-alb" \
  --query "Stacks[0].Outputs[?OutputKey=='ApplicationURL'].OutputValue" --output text)"
CF_DOMAIN="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-03-static-cdn" \
  --query "Stacks[0].Outputs[?OutputKey=='CloudFrontDomainName'].OutputValue" --output text)"
STATIC_BUCKET="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-03-static-cdn" \
  --query "Stacks[0].Outputs[?OutputKey=='StaticAssetsBucketName'].OutputValue" --output text)"

echo "1. Checking ALB Health Endpoint (${APP_URL}/health)..."
curl -fsS "${APP_URL}/health" | python3 -m json.tool

echo "2. Checking REST API Path Rule (${APP_URL}/api/v1/status)..."
curl -fsS "${APP_URL}/api/v1/status" | python3 -c "import sys,json; d=json.load(sys.stdin); print('  Services:', len(d['services']), '| AZ:', d['node']['availability_zone'])"

echo "3. Checking ALB Layer 7 /admin Block Rule (expecting HTTP 403)..."
ADMIN_CODE="$(curl -s -o /dev/null -w "%{http_code}" "${APP_URL}/admin")"
[[ "$ADMIN_CODE" == "403" ]] && echo "  OK: /admin blocked with HTTP 403" || { echo "  FAIL: Expected 403, got $ADMIN_CODE" >&2; exit 1; }

echo "4. Checking CloudFront Static Delivery (https://${CF_DOMAIN}/styles.css)..."
CF_CODE="$(curl -s -o /dev/null -w "%{http_code}" "https://${CF_DOMAIN}/styles.css")"
[[ "$CF_CODE" == "200" ]] && echo "  OK: CloudFront returned HTTP 200" || { echo "  FAIL: Expected 200, got $CF_CODE" >&2; exit 1; }

echo "5. Verifying Direct Public S3 Access is Denied (expecting HTTP 403)..."
S3_CODE="$(curl -s -o /dev/null -w "%{http_code}" "https://${STATIC_BUCKET}.s3.${REGION}.amazonaws.com/styles.css")"
[[ "$S3_CODE" == "403" ]] && echo "  OK: Direct S3 access blocked (HTTP 403 — OAC enforced)" || { echo "  FAIL: Expected 403, got $S3_CODE" >&2; exit 1; }

echo ""
echo "All post-deployment verification checks passed."
