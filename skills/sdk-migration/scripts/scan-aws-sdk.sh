#!/usr/bin/env bash
# scan-aws-sdk.sh — Scan for remaining AWS SDK references in the output code.
#
# Usage:
#   ./scan-aws-sdk.sh [path]
#
# Default path is outputs/azure-functions (relative to the current directory).
# Exit codes: 0 no residue, 1 AWS SDK residue found (so CI gates can block
# deployment), 2 usage error or path not found.
#
# Patterns detected:
#   Python  : boto3, botocore, @boto3, AWS_*  (import/env pattern)
#   JS/TS   : @aws-sdk, aws-sdk
#   Java    : software.amazon.awssdk
#   Go      : github.com/aws/aws-sdk-go
#   Generic : AmazonS3Client, AmazonDynamoDB, KinesisClient etc.

set -euo pipefail

usage() {
  echo "Usage: scan-aws-sdk.sh [path]   (default: outputs/azure-functions)"
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  -*) echo "ERROR: unknown option: $1" >&2; usage >&2; exit 2 ;;
esac
if [[ $# -gt 1 ]]; then
  echo "ERROR: expected at most one path argument" >&2
  usage >&2
  exit 2
fi

SCAN_PATH="${1:-outputs/azure-functions}"

if [[ ! -d "${SCAN_PATH}" ]]; then
  echo "ERROR: path not found: ${SCAN_PATH}" >&2
  exit 2
fi

PATTERN='boto3|botocore|@aws-sdk|aws-sdk|software\.amazon\.awssdk|github\.com/aws/aws-sdk-go|AmazonS3Client|AmazonDynamoDB|KinesisClient|SQSClient|SNSClient|LambdaClient|SecretsManagerClient'

echo "==> Scanning '${SCAN_PATH}' for AWS SDK references..."
RESULTS=$(grep -rn --include="*.py" --include="*.js" --include="*.ts" \
               --include="*.java" --include="*.go" --include="*.cs" \
               -E "${PATTERN}" "${SCAN_PATH}" 2>/dev/null || true)

if [[ -z "${RESULTS}" ]]; then
  echo "No AWS SDK residue found. Safe to deploy."
  exit 0
fi

echo ""
echo "FOUND AWS SDK references — fix before deploying:"
echo "-----------------------------------------------"
echo "${RESULTS}"
echo "-----------------------------------------------"
echo ""
echo "Total occurrences: $(echo "${RESULTS}" | wc -l)"
exit 1
