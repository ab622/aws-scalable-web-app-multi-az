#!/usr/bin/env bash
# ==============================================================================
# CloudPulse — Ordered 5-Layer CloudFormation Deployment Script
#
# Usage:
#   ./scripts/deploy.sh --env prod --region us-east-1
#   ./scripts/deploy.sh --env prod --region us-east-1 \
#     --domain status.example.com --hosted-zone Z0123456789ABC \
#     --cert-arn arn:aws:acm:us-east-1:123456789012:certificate/xxxx \
#     --alert-email ops@example.com
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_NAME="prod"
REGION="us-east-1"
PROJECT_NAME="cloudpulse"
DOMAIN_NAME=""
HOSTED_ZONE_ID=""
CERT_ARN=""
ALERT_EMAIL=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) ENV_NAME="$2"; shift 2 ;;
    --region) REGION="$2"; shift 2 ;;
    --project) PROJECT_NAME="$2"; shift 2 ;;
    --domain) DOMAIN_NAME="$2"; shift 2 ;;
    --hosted-zone) HOSTED_ZONE_ID="$2"; shift 2 ;;
    --cert-arn) CERT_ARN="$2"; shift 2 ;;
    --alert-email) ALERT_EMAIL="$2"; shift 2 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI v2 is required." >&2; exit 1; }

PARAM_FILE="$REPO_ROOT/infra/parameters/${ENV_NAME}.json"
[[ -f "$PARAM_FILE" ]] || { echo "ERROR: Missing parameter file $PARAM_FILE" >&2; exit 1; }

get_param() {
  python3 -c "import json,sys; d=json.load(open('$PARAM_FILE')); print(d['$1']['$2'])"
}

PREFIX="${PROJECT_NAME}-${ENV_NAME}"

echo "=== [1/6] Deploying Layer 01: Network & Perimeter (${PREFIX}-01-network) ==="
aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "${PREFIX}-01-network" \
  --template-file "$REPO_ROOT/infra/stacks/01-network.yaml" \
  --capabilities CAPABILITY_IAM \
  --no-fail-on-empty-changeset \
  --parameter-overrides \
    ProjectName="$PROJECT_NAME" \
    Environment="$ENV_NAME" \
    VpcCidr="$(get_param Network VpcCidr)" \
    HighAvailabilityNat="$(get_param Network HighAvailabilityNat)" \
    FlowLogsRetentionDays="$(get_param Network FlowLogsRetentionDays)" \
    AppPort="$(get_param Network AppPort)"

echo "=== [2/6] Deploying Layer 02: RDS PostgreSQL Multi-AZ (${PREFIX}-02-database) ==="
aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "${PREFIX}-02-database" \
  --template-file "$REPO_ROOT/infra/stacks/02-database.yaml" \
  --no-fail-on-empty-changeset \
  --parameter-overrides \
    ProjectName="$PROJECT_NAME" \
    Environment="$ENV_NAME" \
    DbInstanceClass="$(get_param Database DbInstanceClass)" \
    DbEngineVersion="$(get_param Database DbEngineVersion)" \
    MultiAZ="$(get_param Database MultiAZ)" \
    AllocatedStorageGiB="$(get_param Database AllocatedStorageGiB)" \
    MaxAllocatedStorageGiB="$(get_param Database MaxAllocatedStorageGiB)" \
    BackupRetentionDays="$(get_param Database BackupRetentionDays)" \
    DeletionProtection="$(get_param Database DeletionProtection)"

echo "=== [3/6] Deploying Layer 03: Static Assets S3 & CloudFront OAC (${PREFIX}-03-static-cdn) ==="
aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "${PREFIX}-03-static-cdn" \
  --template-file "$REPO_ROOT/infra/stacks/03-static-cdn.yaml" \
  --no-fail-on-empty-changeset \
  --parameter-overrides \
    ProjectName="$PROJECT_NAME" \
    Environment="$ENV_NAME" \
    PriceClass="$(get_param StaticCdn PriceClass)"

STATIC_BUCKET="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-03-static-cdn" \
  --query "Stacks[0].Outputs[?OutputKey=='StaticAssetsBucketName'].OutputValue" --output text)"
CF_DIST_ID="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-03-static-cdn" \
  --query "Stacks[0].Outputs[?OutputKey=='CloudFrontDistributionId'].OutputValue" --output text)"
CF_DOMAIN="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-03-static-cdn" \
  --query "Stacks[0].Outputs[?OutputKey=='CloudFrontDomainName'].OutputValue" --output text)"

echo "=== [4/6] Uploading static assets & application release bundle to S3 ==="
aws s3 sync "$REPO_ROOT/app/static/" "s3://${STATIC_BUCKET}/" \
  --region "$REGION" \
  --cache-control "public, max-age=86400"

TMP_BUNDLE="$(mktemp /tmp/cloudpulse-app-XXXXXX.tar.gz)"
tar -czf "$TMP_BUNDLE" -C "$REPO_ROOT/app" app.py db.py requirements.txt static/
aws s3 cp "$TMP_BUNDLE" "s3://${STATIC_BUCKET}/releases/app.tar.gz" --region "$REGION"
rm -f "$TMP_BUNDLE"

echo "=== [5/6] Deploying Layer 04: WAF, ALB, EC2 ASG & Route 53 (${PREFIX}-04-compute-and-alb) ==="
aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "${PREFIX}-04-compute-and-alb" \
  --template-file "$REPO_ROOT/infra/stacks/04-compute-and-alb.yaml" \
  --capabilities CAPABILITY_NAMED_IAM \
  --no-fail-on-empty-changeset \
  --parameter-overrides \
    ProjectName="$PROJECT_NAME" \
    Environment="$ENV_NAME" \
    InstanceType="$(get_param Compute InstanceType)" \
    MinSize="$(get_param Compute MinSize)" \
    DesiredCapacity="$(get_param Compute DesiredCapacity)" \
    MaxSize="$(get_param Compute MaxSize)" \
    TargetCpuUtilization="$(get_param Compute TargetCpuUtilization)" \
    WafRateLimitPer5Min="$(get_param Compute WafRateLimitPer5Min)" \
    DomainName="$DOMAIN_NAME" \
    HostedZoneId="$HOSTED_ZONE_ID" \
    CertificateArn="$CERT_ARN"

echo "=== [6/6] Deploying Layer 05: CloudWatch Dashboard, Alarms & SNS (${PREFIX}-05-observability) ==="
aws cloudformation deploy \
  --region "$REGION" \
  --stack-name "${PREFIX}-05-observability" \
  --template-file "$REPO_ROOT/infra/stacks/05-observability.yaml" \
  --no-fail-on-empty-changeset \
  --parameter-overrides \
    ProjectName="$PROJECT_NAME" \
    Environment="$ENV_NAME" \
    AlertEmail="$ALERT_EMAIL" \
    RequestBurstThresholdPerTarget="$(get_param Observability RequestBurstThresholdPerTarget)"

aws cloudfront create-invalidation --distribution-id "$CF_DIST_ID" --paths "/styles.css" "/app.js" >/dev/null

APP_URL="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-04-compute-and-alb" \
  --query "Stacks[0].Outputs[?OutputKey=='ApplicationURL'].OutputValue" --output text)"
DASHBOARD="$(aws cloudformation describe-stacks --region "$REGION" --stack-name "${PREFIX}-05-observability" \
  --query "Stacks[0].Outputs[?OutputKey=='OperationsDashboardName'].OutputValue" --output text)"

echo ""
echo "=================================================================="
echo "CloudPulse (${ENV_NAME}) Deployment Complete"
echo "  Application URL : ${APP_URL}"
echo "  Static CDN URL  : https://${CF_DOMAIN}/styles.css"
echo "  Dashboard       : ${DASHBOARD}"
echo "=================================================================="
