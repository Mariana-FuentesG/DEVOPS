#!/usr/bin/env bash
# ============================================================================
# monitoring/demo-prueba-carga.sh — Prueba de carga HTTP contra pagos-svc (OpenShift/K8s)
# Uso:
#   bash monitoring/demo-prueba-carga.sh
#   APP_URL="https://<tu-route>" DURACION=120 WORKERS=6 bash monitoring/demo-prueba-carga.sh
# ============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="pagos-svc"
DURACION="${DURACION:-120}"
WORKERS="${WORKERS:-6}"
LOAD_PATH="${LOAD_PATH:-/api/pagos}"
REPORT_DIR="$SCRIPT_DIR/reports"
mkdir -p "$REPORT_DIR"
REPORT="$REPORT_DIR/demo-carga-$(date +%Y%m%d-%H%M%S).md"

if [ -z "${APP_URL:-}" ]; then
  HOST="$(kubectl get route "$APP" -o jsonpath='{.spec.host}' 2>/dev/null || true)"
  if [ -z "$HOST" ]; then
    echo "ERROR: No se detectó Route de $APP. Define APP_URL=https://<tu-host> o autentícate con oc/kubectl."
    exit 1
  fi
  APP_URL="https://${HOST}"
fi

URL="${APP_URL}${LOAD_PATH}"
echo "URL objetivo: $URL (${WORKERS} workers durante ${DURACION}s)"

HITS_DIR="$(mktemp -d)"
END=$(( $(date +%s) + DURACION ))

worker() {
  local id="$1"
  local dest="$HITS_DIR/worker-${id}.log"
  while [ "$(date +%s)" -lt "$END" ]; do
    code="$(curl -s -o /dev/null -m 10 -w '%{http_code}' "$URL" 2>/dev/null || echo "000")"
    echo "$code" >> "$dest"
  done
}

for i in $(seq 1 "$WORKERS"); do
  worker "$i" &
done

{
  echo "# Demo Prueba de Carga — pagos-svc ($(date '+%Y-%m-%d %H:%M:%S'))"
  echo ""
  echo "- URL: \`$URL\` | Workers: $WORKERS | Duración: ${DURACION}s"
  echo ""
  echo "| T+ | Réplicas HPA | Pods |"
  echo "|---|---|---|"
} > "$REPORT"

T0="$(date +%s)"
while [ "$(date +%s)" -lt "$END" ]; do
  T_NOW=$(( $(date +%s) - T0 ))
  REPLICAS="$(kubectl get hpa pagos-svc-hpa -o jsonpath='{.status.currentReplicas}' 2>/dev/null || echo '?')"
  PODS="$(kubectl get pods -l "app=$APP" --no-headers 2>/dev/null | awk '{print $1"("$2")"}' | tr '\n' ' ' || echo '-')"
  echo "T+${T_NOW}s | réplicas=$REPLICAS | $PODS"
  echo "| ${T_NOW}s | $REPLICAS | $PODS |" >> "$REPORT"
  sleep 15
done

wait

TOTAL="$(cat "$HITS_DIR"/worker-*.log 2>/dev/null | wc -l | tr -d ' ')"
OK_2XX="$(cat "$HITS_DIR"/worker-*.log 2>/dev/null | grep -cE '^20[0-9]$' || true)"
ERR_5XX="$(cat "$HITS_DIR"/worker-*.log 2>/dev/null | grep -cE '^5[0-9]{2}$' || true)"
OTHER_ERR=$(( TOTAL - OK_2XX ))
rm -rf "$HITS_DIR"

{
  echo ""
  echo "## Resumen"
  echo "- Peticiones totales: **$TOTAL**"
  echo "- Respuestas 2xx: **$OK_2XX**"
  echo "- Errores 5xx: **$ERR_5XX**"
  echo "- Otros errores/timeouts: **$OTHER_ERR**"
} >> "$REPORT"

echo ""
echo "=== Carga completada ==="
echo "Peticiones: $TOTAL | 2xx: $OK_2XX | 5xx: $ERR_5XX | Otros: $OTHER_ERR"
echo "Evidencia guardada en: $REPORT"
