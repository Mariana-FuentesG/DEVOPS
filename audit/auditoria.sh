#!/usr/bin/env bash
# ============================================================================
# audit/auditoria.sh — Auditoría automatizada de cumplimiento y seguridad (IE5/IE6)
#
# Valida automáticamente antes de construir/desplegar:
#   1. Ausencia de archivos sensibles rastreados en Git (.env, secrets.txt, .pem, .key)
#   2. Ausencia de secretos o credenciales hardcodeados en el código fuente
#   3. Reglas de endurecimiento en Dockerfile (usuario no-root, HEALTHCHECK)
#   4. Reglas de cumplimiento en k8s/ y k8s/monitoring/ (probes, limits, non-root,
#      anotaciones Prometheus, stack Prometheus + Pushgateway + Grafana)
#   5. Integridad del dashboard Grafana versionado (las 4 métricas obligatorias IE3)
#
# Falla con código de salida != 0 si se detecta cualquier incumplimiento crítico.
# ============================================================================
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

FAILS=0
pass() { echo "  [OK]   $*"; }
fail() { echo "  [FAIL] $*"; FAILS=$((FAILS + 1)); }

echo "============================================================"
echo " AUDITORÍA AUTOMATIZADA DE CUMPLIMIENTO (EP3 - IE5 / IE6)"
echo "============================================================"

# ----------------------------------------------------------------------------
# 1. Detección de archivos sensibles rastreados por Git
# ----------------------------------------------------------------------------
echo ""
echo "[1/5] Verificando archivos sensibles rastreados por Git..."
FORBIDDEN_FILES="$(git ls-files | grep -E '(^|/)(secrets\.txt|\.env(\..+)?|.*\.pem|.*\.key)$' || true)"
if [ -n "$FORBIDDEN_FILES" ]; then
  fail "Archivos sensibles rastreados en Git: $FORBIDDEN_FILES"
else
  pass "Sin archivos sensibles (.env, secrets.txt, .pem, .key) en el índice Git"
fi

# ----------------------------------------------------------------------------
# 2. Detección de secretos / credenciales hardcodeados en archivos versionados
# ----------------------------------------------------------------------------
echo ""
echo "[2/5] Escaneando secretos hardcodeados en archivos versionados..."
SECRET_HITS="$(git ls-files \
  | grep -v -E '^audit/auditoria\.sh$|^docs/|^monitoring/.*\.sh$' \
  | xargs -r grep -nE '(AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|sha256~[A-Za-z0-9_-]{20,}|-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----|aws_secret_access_key[[:space:]]*=[[:space:]]*[A-Za-z0-9/+=]{20,}|(SONAR_TOKEN|SNYK_TOKEN|GITHUB_TOKEN|OPENSHIFT_TOKEN)[[:space:]]*=[[:space:]]*["'\'']?[A-Za-z0-9_\-]{16,})' 2>/dev/null || true)"

if [ -n "$SECRET_HITS" ]; then
  fail "Se detectaron posibles secretos/credenciales hardcodeados:"
  echo "$SECRET_HITS" | sed 's/^/         /'
else
  pass "Sin secretos o tokens hardcodeados detectados"
fi

# ----------------------------------------------------------------------------
# 3. Cumplimiento de Dockerfile
# ----------------------------------------------------------------------------
echo ""
echo "[3/5] Validando endurecimiento de Dockerfile..."
if [ ! -f Dockerfile ]; then
  fail "No existe Dockerfile en la raíz"
else
  grep -qE '^USER[[:space:]]+[a-zA-Z0-9_-]+' Dockerfile && ! grep -qE '^USER[[:space:]]+(root|0)$' Dockerfile \
    && pass "Dockerfile ejecuta con usuario no-root" \
    || fail "Dockerfile debe definir USER no-root"

  grep -qE '^HEALTHCHECK[[:space:]]+' Dockerfile \
    && pass "Dockerfile incluye HEALTHCHECK" \
    || fail "Dockerfile debe incluir HEALTHCHECK"
fi

# ----------------------------------------------------------------------------
# 4. Cumplimiento de manifiestos Kubernetes (k8s/ y k8s/monitoring/)
# ----------------------------------------------------------------------------
echo ""
echo "[4/5] Validando manifiestos Kubernetes (k8s/)..."
K8S_DEPLOY="k8s/deployment.yaml"
if [ ! -f "$K8S_DEPLOY" ]; then
  fail "No existe $K8S_DEPLOY"
else
  for check in \
    "readinessProbe:/actuator/health/readiness" \
    "livenessProbe:/actuator/health/liveness" \
    "limits:limits:" \
    "runAsNonRoot:runAsNonRoot: true" \
    "allowPrivilegeEscalation:allowPrivilegeEscalation: false" \
    "prometheus-scrape:prometheus.io/scrape"
  do
    label="${check%%:*}"
    pattern="${check#*:}"
    if grep -q "$pattern" "$K8S_DEPLOY"; then
      pass "k8s/deployment.yaml cumple '$label'"
    else
      fail "k8s/deployment.yaml no incluye '$label' ($pattern)"
    fi
  done
fi

for req_k8s in \
  k8s/service.yaml \
  k8s/route.yaml \
  k8s/hpa.yaml \
  k8s/monitoring/prometheus-config.yaml \
  k8s/monitoring/prometheus.yaml \
  k8s/monitoring/pushgateway.yaml \
  k8s/monitoring/grafana.yaml
do
  if [ -f "$req_k8s" ]; then
    pass "Manifiesto presente: $req_k8s"
  else
    fail "Falta manifiesto obligatorio: $req_k8s"
  fi
done

# ----------------------------------------------------------------------------
# 5. Validación del dashboard Grafana versionado (IE3: 4 métricas obligatorias)
# ----------------------------------------------------------------------------
echo ""
echo "[5/5] Validando dashboard versionado (monitoring/grafana-dashboard.json)..."
GF_DASH="monitoring/grafana-dashboard.json"

if [ ! -f "$GF_DASH" ]; then
  fail "Falta dashboard versionado: $GF_DASH"
else
  if python3 -m json.tool "$GF_DASH" >/dev/null 2>&1; then
    pass "JSON válido: $GF_DASH"
  else
    fail "JSON inválido: $GF_DASH"
  fi

  for metric in \
    "pagos_cicd_deploy_duration_seconds" \
    "pagos_cicd_test_coverage_percent" \
    "process_cpu_usage" \
    "jvm_memory_used_bytes" \
    "http_server_requests_seconds_count" \
    "up"
  do
    if grep -q "$metric" "$GF_DASH"; then
      pass "Dashboard Grafana incluye métrica '$metric'"
    else
      fail "Dashboard Grafana no incluye métrica '$metric'"
    fi
  done
fi

echo ""
echo "============================================================"
if [ "$FAILS" -gt 0 ]; then
  echo " AUDITORÍA FALLIDA: $FAILS incumplimiento(s) crítico(s)."
  echo " El pipeline se detiene para proteger producción."
  echo "============================================================"
  exit 1
fi

echo " AUDITORÍA APROBADA: 0 incumplimientos críticos."
echo "============================================================"
