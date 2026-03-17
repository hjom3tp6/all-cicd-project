#!/bin/bash
# Trading System Health Check Script
# Managed by Ansible (static script)

set -euo pipefail

ENV_FILE="/etc/sysconfig/trading-app"
if [ -r "$ENV_FILE" ]; then
  set -a
  . "$ENV_FILE"
  set +a
fi

MANAGEMENT_PORT="${MANAGEMENT_SERVER_PORT:-8081}"
HEALTH_URL="http://localhost:${MANAGEMENT_PORT}/actuator/health"
MAX_RETRIES="${HEALTHCHECK_MAX_RETRIES:-5}"
RETRY_DELAY="${HEALTHCHECK_RETRY_DELAY:-5}"

for i in $(seq 1 "$MAX_RETRIES"); do
  HTTP_STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$HEALTH_URL" || echo "000")

  if [ "$HTTP_STATUS" = "200" ]; then
    echo "Trading System is healthy (attempt $i)"
    exit 0
  fi

  echo "Health check attempt $i/$MAX_RETRIES - Status: $HTTP_STATUS"
  sleep "$RETRY_DELAY"
done

echo "Trading System health check failed after $MAX_RETRIES attempts"
exit 1
