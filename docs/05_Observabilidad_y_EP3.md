# Evaluación Parcial N°3 — Observabilidad, Kubernetes en la Nube y Cumplimiento

Este documento extiende la documentación de EP2 (`docs/00_Resumen.md` – `docs/04_Despliegue.md`) incorporando los bloques de **EP3**: observabilidad con **Prometheus + Pushgateway + Grafana**, despliegue automatizado en **Kubernetes en la nube (Red Hat OpenShift Developer Sandbox)** mediante **GHCR**, políticas de cumplimiento en 3 vías y demostración del freno automático del pipeline.

---

## 1. Mapa del Pipeline Extendido (EP2 + EP3)

```mermaid
flowchart LR
    subgraph Gates["Compuertas de Calidad, Seguridad y Cumplimiento (IE5 / IE6)"]
        T["1. test\nJUnit + Cucumber + JaCoCo 100%\n(extrae cobertura %)"]
        A["2. audit\naudit/auditoria.sh\n(secretos, Docker, K8s, dashboard)"]
        S["3. security\nSnyk SCA\n(severity >= high)"]
        SQ["4. sonarqube\nSonarCloud Quality Gate\n(wait=true)"]
    end

    B["5. build\nDocker build + non-root\n+ Trivy CRITICAL/HIGH"]
    D2["6. deploy (EP2)\nDocker Swarm 2 réplicas\n+ verificación /actuator/*"]
    D3["7. deploy-cloud (EP3)\nEnvironment: production\nGHCR + kubectl apply k8s/\n+ Prometheus/Pushgateway/Grafana\n+ push cobertura y tiempo deploy"]

    T --> SQ
    T --> B
    A --> B
    S --> B
    SQ --> B
    B --> D2
    D2 --> D3
```

> **Regla de freno (IE6):** Ningún job de calidad, seguridad o cumplimiento tiene `continue-on-error: true`. Si cualquiera falla, `build`, `deploy` y `deploy-cloud` quedan en estado **`Skipped`** y producción permanece intacta.

---

## 2. Estructura de Carpetas EP3

| Carpeta / Archivo | Propósito | Indicador |
|---|---|---|
| `pom.xml`, `src/main/resources/application.yml` | Instrumentación Spring Boot Actuator + Micrometer Prometheus (`/actuator/health`, `/actuator/health/readiness`, `/actuator/health/liveness`, `/actuator/prometheus`) y logs ISO-8601 | IE1 |
| `src/test/.../ObservabilityEndpointTest.java` | Pruebas automatizadas de `/actuator/health`, probes y `/actuator/prometheus` | IE1 |
| `k8s/deployment.yaml`, `service.yaml`, `route.yaml`, `hpa.yaml` | Manifiestos Kubernetes versionados (2–4 réplicas, probes Actuator, `runAsNonRoot`, `allowPrivilegeEscalation: false`, anotaciones Prometheus, Route HTTPS) | IE2 |
| `k8s/monitoring/prometheus-config.yaml`, `prometheus.yaml`, `pushgateway.yaml`, `grafana.yaml` | Stack de observabilidad desplegado por el pipeline en el mismo clúster (Prometheus con reglas de alerta, Pushgateway para métricas CI/CD y Grafana preconfigurado) | IE1 / IE2 / IE3 |
| `monitoring/grafana-dashboard.json` | Dashboard Grafana versionado como código (cargado como ConfigMap por el pipeline) con las 4 métricas obligatorias + disponibilidad + réplicas Ready | IE3 |
| `monitoring/prometheus.yml`, `docker-compose.observability.yml` | Stack local reproducible de Prometheus + Pushgateway + Grafana | IE1 / IE3 |
| `monitoring/demo-auto-reparacion.sh`, `demo-prueba-carga.sh` | Demos en vivo de auto-reparación (self-healing) y prueba de carga HTTP/HPA | IE1 / IE2 |
| `audit/auditoria.sh` | Script personalizado de auditoría de cumplimiento (secretos hardcodeados, archivos prohibidos, Dockerfile, manifiestos `k8s/` y dashboard versionado) | IE5 / IE6 |

---

## 3. Política → Herramienta → Verificación (IE5)

| Política de cumplimiento | Herramienta | Verificación automatizada |
|---|---|---|
| Cobertura mínima de líneas al 100% y pruebas BDD | JaCoCo + JUnit + Cucumber (`mvn -B verify`) | Job `test` falla automáticamente si cobertura < 100% o falla cualquier test |
| Quality Gate de código, vulnerabilidades y code smells | SonarCloud (`sonar-maven-plugin`) | Job `sonarqube` espera resultado con `-Dsonar.qualitygate.wait=true` |
| Dependencias Maven sin CVEs altos/críticos actualizables | Snyk SCA + Dependabot | Job `security` ejecuta `snyk test --severity-threshold=high --fail-on=upgradable` |
| Imagen Docker sin CVEs críticos/altos parcheables en SO | Trivy (`aquasecurity/trivy-action`) | Job `build` escanea la imagen con `severity: CRITICAL,HIGH`, `exit-code: 1` |
| Sin secretos hardcodeados, contenedor no-root, probes/límites K8s y dashboard completo | Script propio `audit/auditoria.sh` | Job `audit` falla con código de salida `1` ante cualquier hallazgo |
| Revisión obligatoria y checks antes de integrar a `main` / `develop` | Flujo de Pull Requests + `environment: production` en `pipeline.yml` (y GitHub Branch Protection Rules configurable por el propietario `admin` del repositorio) | Integración por PR (`#6`, `#7`) con checks obligatorios sin `continue-on-error`; nota: en `Mariana-FuentesG/DEVOPS` la pestaña `Settings` (Branch Protection / Environment reviewers) requiere rol `admin` del propietario del repositorio |

---

## 4. Las 4 Métricas Obligatorias del Dashboard (IE3)

El dashboard [monitoring/grafana-dashboard.json](../monitoring/grafana-dashboard.json) es código versionado que el pipeline carga automáticamente en Grafana (ConfigMap `grafana-dashboard-ep3`):

| Métrica exigida | Fuente / Origen | Expresión PromQL en Grafana |
|---|---|---|
| **Tiempo de despliegue** | Pipeline GitHub Actions → Pushgateway | `pagos_cicd_deploy_duration_seconds` |
| **Cobertura de pruebas** | Pipeline GitHub Actions (`jacoco.xml`) → Pushgateway | `pagos_cicd_test_coverage_percent` |
| **Uso de CPU / Memoria** | Actuator `/actuator/prometheus` (JVM/cgroup) | `process_cpu_usage{application="pagos-svc"}`, `jvm_memory_used_bytes{application="pagos-svc",area="heap"}` |
| **Errores registrados y disponibilidad** | Actuator `/actuator/prometheus` + Prometheus scrape | `http_server_requests_seconds_count{application="pagos-svc",status=~"5.."}`, `up{job="pagos-svc"}` |

---

## 5. Justificación Técnica y Toma de Decisiones (IE4)

> **IMPORTANTE (Política de integridad académica Duoc UC):** Las siguientes subsecciones de justificación técnica, toma de decisiones y conclusiones deben ser redactadas directamente por los integrantes del equipo **sin apoyo de Inteligencia Artificial**.

### 5.1 Por qué elegimos cada herramienta
`[COMPLETAR POR EL EQUIPO — SIN IA: explicar con sus propias palabras por qué se eligieron Spring Boot Actuator + Prometheus + Pushgateway + Grafana, Kubernetes en Red Hat OpenShift Developer Sandbox + GHCR, SonarCloud, Snyk, Trivy, audit/auditoria.sh y Branch Protection Rules.]`

### 5.2 Panel → Decisión → Acción (ejemplos reales del proyecto)
`[COMPLETAR POR EL EQUIPO — SIN IA: completar con al menos 4 decisiones reales basadas en las métricas del dashboard (Tiempo de despliegue, Cobertura, CPU/Memoria, Errores 5xx/Disponibilidad).]`

| Panel / Señal observada | Umbral o anomalía detectada | Decisión técnica y acción concreta |
|---|---|---|
| Tiempo de despliegue (`pagos_cicd_deploy_duration_seconds`) | `[Completar por el equipo]` | `[Completar por el equipo]` |
| Cobertura de pruebas (`pagos_cicd_test_coverage_percent`) | `[Completar por el equipo]` | `[Completar por el equipo]` |
| Uso de CPU / Memoria y HPA | `[Completar por el equipo]` | `[Completar por el equipo]` |
| Errores 5xx / Disponibilidad (`up`) | `[Completar por el equipo]` | `[Completar por el equipo]` |

---

## 6. Registro de Evidencias (IE1 – IE6)

Guardar las capturas en `docs/evidencias-ep3/` (los enlaces en vivo ya verificados en OpenShift Developer Sandbox y GitHub Actions se detallan a continuación):

- **IE1 (Monitoreo, salud, métricas y logs):**
  - App pública `pagos-svc`: https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/api/pagos
  - Salud (`/actuator/health`): https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/health (`status: UP`, probes `liveness` y `readiness` activos)
  - Métricas Prometheus (`/actuator/prometheus`): https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/prometheus
  - Prometheus UI (Targets `pagos-svc` y `pushgateway` en estado `UP` + 4 reglas de alerta): https://prometheus-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com
  - Logs del pod (`oc logs -l app=pagos-svc`): `[adjuntar captura en docs/evidencias-ep3/]`
- **IE2 (Despliegue Kubernetes en la nube ejecutado por el pipeline):**
  - Pull Request de integración EP3 (`feature/ep3-observabilidad` → `develop`): https://github.com/Mariana-FuentesG/DEVOPS/pull/6
  - Run de GitHub Actions con los 7 jobs en verde (incluye `deploy` EP2 Swarm + `deploy-cloud` en OpenShift Sandbox): https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46101661607
  - Pods, Services, HPA y Routes en OpenShift Sandbox (`oc get pods,svc,hpa,route`): `[adjuntar captura en docs/evidencias-ep3/]`
  - Reporte de auto-reparación (`monitoring/demo-auto-reparacion.sh`) y prueba de carga (`monitoring/demo-prueba-carga.sh`): `[adjuntar si se ejecutan capturas locales]`
- **IE3 (Dashboard Grafana con las 4 métricas obligatorias):**
  - Dashboard Grafana en vivo (`Pagos (TicketWave) - Observabilidad y CI/CD (EP3)`): https://grafana-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/d/pagos-ep3-dashboard/pagos-ticketwave-observabilidad-y-ci-cd-ep3
  - Pushgateway CI/CD (expone `pagos_cicd_test_coverage_percent`, `pagos_cicd_deploy_duration_seconds` y `pagos_k8s_ready_replicas`): https://pushgateway-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com
  - Captura del Dashboard Grafana mostrando las 4 métricas: `[adjuntar captura en docs/evidencias-ep3/]`
- **IE5 (Cumplimiento automatizado):**
  - Proyecto SonarCloud (Quality Gate Passed, 0 vulnerabilidades): https://sonarcloud.io/project/overview?id=benjamin1275_pagos-svc-ep3
  - Captura de Quality Gate en SonarCloud: `[adjuntar captura en docs/evidencias-ep3/]`
  - Control de flujo y `environment: production`: verificado en `.github/workflows/pipeline.yml` y PRs `#6`/`#7` (nota: la configuración de *Branch Protection Rules* en `Settings` requiere rol `admin` del propietario del repositorio).
- **IE6 (Demostración del freno automático del pipeline):**
  - PR con secreto ficticio inyectado (`demo/freno-pipeline-ie6`, cerrado sin mergear): https://github.com/Mariana-FuentesG/DEVOPS/pull/7
  - Run en rojo demostrando `Auditoría de cumplimiento` = `failure` ❌ y `build`, `deploy`, `deploy-cloud` = `skipped`: https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46102264810
  - Captura del grafo de jobs en GitHub Actions (rojo + `Skipped`): `[adjuntar captura en docs/evidencias-ep3/]`

---

## 7. Conclusiones del Equipo

`[COMPLETAR POR EL EQUIPO — SIN IA: redactar las conclusiones técnicas finales del equipo sobre la incorporación de observabilidad, métricas y cumplimiento en el ciclo de vida del microservicio pagos-svc.]`
