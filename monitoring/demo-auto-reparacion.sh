#!/usr/bin/env bash
# ============================================================================
# monitoring/demo-auto-reparacion.sh — Demo en vivo de self-healing (OpenShift/K8s)
# Uso: con `oc` o `kubectl` autenticado en tu namespace de OpenShift Sandbox:
#   bash monitoring/demo-auto-reparacion.sh
# ============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="pagos-svc"
REPORT_DIR="$SCRIPT_DIR/reports"
mkdir -p "$REPORT_DIR"
REPORT="$REPORT_DIR/demo-autoreparacion-$(date +%Y%m%d-%H%M%S).md"

echo "=== Estado inicial de pods ==="
kubectl get pods -l "app=$APP" -o wide

POD_TARGET="$(kubectl get pods -l "app=$APP" -o jsonpath='{.items[0].metadata.name}')"
echo ""
echo "Eliminando pod $POD_TARGET para demostrar auto-reparación..."
T0="$(date +%s)"
kubectl delete pod "$POD_TARGET"

{
  echo "# Demo Auto-reparación — pagos-svc ($(date '+%Y-%m-%d %H:%M:%S'))"
  echo ""
  echo "Pod eliminado: \`$POD_TARGET\`"
  echo ""
  echo "| T+ | Pods | Ready |"
  echo "|---|---|---|"
} > "$REPORT"

for _ in $(seq 1 40); do
  T_NOW=$(( $(date +%s) - T0 ))
  READY_N="$(kubectl get deploy "$APP" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo 0)"
  READY_N="${READY_N:-0}"
  DESIRED="$(kubectl get deploy "$APP" -o jsonpath='{.spec.replicas}' 2>/dev/null || echo 2)"
  LINE="$(kubectl get pods -l "app=$APP" --no-headers 2>/dev/null | awk '{print $1" "$2" "$3}' | tr '\n' '; ')"

  echo "T+${T_NOW}s | Ready=${READY_N}/${DESIRED} | $LINE"
  echo "| ${T_NOW}s | $LINE | ${READY_N}/${DESIRED} |" >> "$REPORT"

  if [ "$READY_N" -ge "$DESIRED" ] && ! kubectl get pod "$POD_TARGET" >/dev/null 2>&1; then
    echo "Recuperación completa (${READY_N}/${DESIRED} Ready) en T+${T_NOW}s"
    echo "" >> "$REPORT"
    echo "**Recuperación completa:** ${READY_N}/${DESIRED} réplicas Ready en **T+${T_NOW}s**." >> "$REPORT"
    break
  fi
  sleep 5
done

echo "Evidencia guardada en: $REPORT"
