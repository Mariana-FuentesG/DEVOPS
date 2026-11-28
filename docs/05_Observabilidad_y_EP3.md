# Pagos — Observabilidad, Kubernetes Cloud y Cumplimiento (EP3)

Este documento continúa la documentación de EP2 (`docs/00_Resumen.md` a `docs/04_Despliegue.md`) con las piezas agregadas en EP3: monitoreo con Prometheus, Pushgateway y Grafana, despliegue en Red Hat OpenShift Developer Sandbox desde GitHub Actions usando GHCR, controles de cumplimiento y la prueba de detención automática del pipeline.

## 1. Mapa del Pipeline (EP2 + EP3)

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

Ningún job de calidad, seguridad o cumplimiento tiene `continue-on-error: true`. Si cualquiera falla, `build`, `deploy` y `deploy-cloud` quedan en `Skipped` y no se modifica el entorno desplegado.

## 2. Archivos y carpetas agregadas en EP3

| Carpeta / Archivo | Propósito | Indicador |
| --- | --- | --- |
| `pom.xml`, `src/main/resources/application.yml` | Spring Boot Actuator y Micrometer Prometheus (`/actuator/health`, probes `readiness`/`liveness`, `/actuator/prometheus`) y logs ISO-8601 | IE1 |
| `src/test/.../ObservabilityEndpointTest.java` | Pruebas de `/actuator/health`, probes y `/actuator/prometheus` | IE1 |
| `k8s/deployment.yaml`, `service.yaml`, `route.yaml`, `hpa.yaml` | Manifiestos Kubernetes del servicio (2–4 réplicas, probes, `runAsNonRoot`, `allowPrivilegeEscalation: false`, anotaciones Prometheus y Route HTTPS) | IE2 |
| `k8s/monitoring/prometheus-config.yaml`, `prometheus.yaml`, `pushgateway.yaml`, `grafana.yaml` | Stack de observabilidad desplegado por el pipeline en el mismo clúster (Prometheus con 4 reglas de alerta, Pushgateway y Grafana) | IE1 / IE2 / IE3 |
| `monitoring/grafana-dashboard.json` | Dashboard de Grafana versionado y cargado como ConfigMap con las 4 métricas exigidas, disponibilidad y réplicas Ready | IE3 |
| `monitoring/prometheus.yml`, `docker-compose.observability.yml` | Stack local para levantar Prometheus, Pushgateway y Grafana | IE1 / IE3 |
| `monitoring/demo-auto-reparacion.sh`, `demo-prueba-carga.sh` | Scripts para pruebas de auto-reparación y carga HTTP sobre Kubernetes | IE1 / IE2 |
| `audit/auditoria.sh` | Script de auditoría (secretos hardcodeados, archivos sensibles, Dockerfile, manifiestos `k8s/` y dashboard) | IE5 / IE6 |

## 3. Política, herramienta y verificación (IE5)

| Política de cumplimiento | Herramienta | Verificación automatizada |
| --- | --- | --- |
| Cobertura de líneas al 100% y pruebas BDD | JaCoCo + JUnit + Cucumber (`mvn -B verify`) | Job `test` falla si baja del 100% o falla alguna prueba |
| Quality Gate de código y seguridad | SonarCloud (`sonar-maven-plugin`) | Job `sonarqube` espera el resultado con `-Dsonar.qualitygate.wait=true` |
| Dependencias Maven sin CVEs altos/críticos actualizables | Snyk SCA + Dependabot | Job `security` corre `snyk test --severity-threshold=high --fail-on=upgradable` |
| Imagen Docker sin CVEs críticos/altos parcheables | Trivy (`aquasecurity/trivy-action`) | Job `build` escanea con `severity: CRITICAL,HIGH` y `exit-code: 1` |
| Sin secretos en código, contenedor no-root, manifiestos K8s y dashboard completo | Script propio `audit/auditoria.sh` | Job `audit` corta el flujo con `exit 1` ante cualquier hallazgo |
| Revisión y checks antes de integrar a `main` / `develop` | GitHub Ruleset (Branch Protection) + `environment: production` en `pipeline.yml` | El merge queda bloqueado hasta tener 1 aprobación y los 5 checks obligatorios en verde (ver sección 3.1) |

### 3.1 Reglas de protección de ramas (Branch Protection / Ruleset)

En `Settings → Rules → Rulesets` del repositorio se configuró el ruleset **Proteccion main y develop (EP3 IE5)**, activo sobre `main` y `develop`:

| Regla | Configuración | Qué asegura |
| --- | --- | --- |
| Require a pull request before merging | 1 aprobación obligatoria, se descartan aprobaciones antiguas si hay nuevos commits y se exige resolver las conversaciones | Ningún cambio llega a producción sin revisión de otra persona (trazabilidad y control de cambios) |
| Require status checks to pass | `Pruebas y cobertura (JaCoCo)`, `Auditoría de cumplimiento (secretos, Docker, K8s)`, `Análisis de seguridad (Snyk)`, `Quality Gate (SonarCloud)`, `Construir imagen Docker y escanear (Trivy)` | El botón de merge queda bloqueado si falla cualquier compuerta de calidad o seguridad |
| Block force pushes | Activado | No se puede reescribir el historial de las ramas protegidas |
| Restrict deletions | Activado | No se pueden borrar `main` ni `develop` |

Con esto el control queda en dos niveles: el pipeline detiene `build`, `deploy` y `deploy-cloud` cuando falla una compuerta (IE6), y GitHub impide integrar el cambio a la rama protegida mientras esa compuerta siga en rojo o falte la revisión.

![Ruleset de protección de ramas en GitHub](evidencias-ep3/branch_protection.png)

![Pull Request bloqueado por la protección de rama](evidencias-ep3/merge_bloqueado.png)

## 4. Métricas del dashboard (IE3)

El dashboard [monitoring/grafana-dashboard.json](../monitoring/grafana-dashboard.json) se carga en Grafana mediante el ConfigMap `grafana-dashboard-ep3` desde el pipeline:

| Métrica | Origen | Consulta PromQL |
| --- | --- | --- |
| Tiempo de despliegue | Pipeline GitHub Actions → Pushgateway | `pagos_cicd_deploy_duration_seconds` |
| Cobertura de pruebas | Pipeline GitHub Actions (`jacoco.xml`) → Pushgateway | `pagos_cicd_test_coverage_percent` |
| Uso de CPU y memoria | `/actuator/prometheus` (JVM/cgroup) | `process_cpu_usage{application="pagos-svc"}`, `jvm_memory_used_bytes{application="pagos-svc",area="heap"}` |
| Errores 5xx y disponibilidad | `/actuator/prometheus` + scrape de Prometheus | `http_server_requests_seconds_count{application="pagos-svc",status=~"5.."}`, `up{job="pagos-svc"}` |

## 5. Justificación técnica y toma de decisiones (IE4)

### 5.1 Por qué elegimos cada herramienta

Se opto por utilizar herramientas como **prometheus**, **grafana** porque ademas de que son parte del ramo, son estandares en la industria y nos permiten tener una visibilidad completa de nuestro microservicio,ademas de que estas herramientas cuentan con una gran comunidad y documentación.

Por otro lado se decidio utilizar OpenShift Developer Sandbox de Red Hat, ya que nos permite tener un entorno de Kubernetes en la nube para poder desplegar nuestro microservicio y probar todas las funcionalidades de la EP3. Y en este caso nos sirvio como un entorno real adicional para poder probar y testear el proyecto y el dashboard de grafana ademas de usarlo como entorno real de despliegue a falta de la utilización de AWS Academy por falta de creditos del mismo.

En cuanto a SonarCloud o Snyk, se opto por estas herramientas para complementar las diversas capas de trabajo del proyecto, en este caso la seguridad, la calidad del codigo y las dependencias del proyecto.

### 5.2 Panel, señal y acción (ejemplos reales del proyecto)

| Panel / Señal | Valor medido y umbral | Acción a tomar |
| --- | --- | --- |
| Tiempo de despliegue (`pagos_cicd_deploy_duration_seconds`) | Entre 115s y 120s. Revisar si pasa de 300s. | Mirar los pasos de `deploy-cloud` en Actions para ver si falló la caché de Docker/Maven o si algún pod se demoró en pasar el `readinessProbe`. |
| Cobertura de pruebas (`pagos_cicd_test_coverage_percent`) | 100%. El job `test` exige 100% y Prometheus alerta bajo 80% (`PagosCoberturaBaja`). | Si baja la cobertura el pipeline se detiene; se revisa el reporte de JaCoCo y se agregan pruebas antes de volver a subir el cambio. |
| Uso de CPU / Memoria y HPA | CPU entre 1% y 11%, Heap ~40 MiB. Alerta si CPU pasa 70% por 2 min (`PagosCpuAlta`). | El HPA sube de 2 a 4 pods al pasar 70% de CPU; si el uso se mantiene alto o sube mucho el Heap, se revisa la carga y los `limits` en `k8s/deployment.yaml`. |
| Errores 5xx y disponibilidad (`up`) | `up = 1` y 0 errores 5xx. Alerta si `up == 0` (`PagosServicioCaido`) o suben los 5xx (`PagosErrores5xxDetectados`). | Revisar `oc logs -l app=pagos-svc` y el estado de los pods; si ocurrió tras un despliegue, volver a la imagen anterior usando su tag SHA en GHCR. |

## 6. Evidencias (IE1 – IE6)

Todas las capturas corresponden a ejecuciones reales en GitHub Actions y Red Hat OpenShift Developer Sandbox (`b-gonzalez5-dev`).

### IE1 — Monitoreo, salud, métricas, logs y alertas

- Página web `pagos-svc`: <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/>
- Swagger UI: <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/swagger-ui/index.html>
- Salud (`/actuator/health`): <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/health>
- Métricas (`/actuator/prometheus`): <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/prometheus>
- Prometheus UI (targets y alertas): <https://prometheus-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com>

![Actuator Health UP](evidencias-ep3/up.png)

![Prometheus Targets UP](evidencias-ep3/prometheus.png)

![Reglas de alerta en Prometheus](evidencias-ep3/prometheus_alerts.png)

### IE2 — Despliegue en Kubernetes Cloud desde el pipeline

- Pull Request de integración EP3 (`feature/ep3-observabilidad` → `develop`): <https://github.com/Mariana-FuentesG/DEVOPS/pull/6>
- Ejecución completa en verde (7/7 jobs, incluye Swarm EP2 y `deploy-cloud` en OpenShift): <https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46101661607>

![Pipeline CI/CD 7/7 jobs en verde](evidencias-ep3/jobs.png)

![PR de integración EP3](evidencias-ep3/pr_integracion.png)

![Pods, Services, HPA, Routes y logs en OpenShift Sandbox](evidencias-ep3/logs_openshift.png)

![Página web pagos-svc desplegada en la nube](evidencias-ep3/ui.png)

![Prueba de API en Swagger UI en la nube](evidencias-ep3/swagger.png)

### IE3 — Dashboard Grafana y Pushgateway CI/CD

- Dashboard Grafana: <https://grafana-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/d/pagos-ep3-dashboard/pagos-ticketwave-observabilidad-y-ci-cd-ep3>
- Pushgateway CI/CD: <https://pushgateway-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com>

![Dashboard Grafana EP3 con las 4 métricas obligatorias](evidencias-ep3/grafana.png)

![Métricas CI/CD en Pushgateway](evidencias-ep3/pushgateway.png)

### IE5 — Políticas de cumplimiento

- SonarCloud Quality Gate (`Passed`, 0 issues, Security Rating A): <https://sonarcloud.io/project/overview?id=benjamin1275_pagos-svc-ep3>

![Quality Gate Passed en SonarCloud](evidencias-ep3/quality_gate_sonar.png)

### IE6 — Demostración del freno del pipeline

- PR con secreto ficticio inyectado (`demo/freno-pipeline-ie6`, cerrado sin mergear): <https://github.com/Mariana-FuentesG/DEVOPS/pull/7>
- Ejecución en rojo (`Auditoría de cumplimiento` falló y `build`, `deploy`, `deploy-cloud` quedaron en `skipped`): <https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46102264810>

![Freno automático del pipeline en GitHub Actions](evidencias-ep3/demo_freno.png)

**Caso 1 — Falla crítica de seguridad (PR `#7`):** se inyectó un secreto ficticio; el job `audit` falló y el resto del flujo quedó en `skipped`.

**Caso 2 — Falla crítica de calidad (PR `#24`):** se agregó el método `PagoService.totalPorEstado` sin pruebas unitarias. La regla `jacoco:check` del `pom.xml` exige 100% de cobertura de líneas y la cobertura bajó a 92%, por lo que `mvn -B verify` terminó en `BUILD FAILURE` (*"lines covered ratio is 0.92, but expected minimum is 1.00"*). El job `Pruebas y cobertura (JaCoCo)` falló, `sonarqube`, `build`, `deploy` y `deploy-cloud` quedaron en `skipped` y el ruleset de `develop` bloqueó el merge. El PR se cerró sin mergear.

- PR de freno por calidad: <https://github.com/Mariana-FuentesG/DEVOPS/pull/24>
- Ejecución en rojo: <https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46171939406>

![Freno del pipeline por cobertura insuficiente](evidencias-ep3/demo_freno_calidad.png)

## 7. Conclusiones

Como conclusión final, pasamos de compilar, probar y desplegar de manera local a tener visibilidad real en un entorno como lo es la nube, con logs, métricas, alertas y dashboard, pudiéndonos acercar un poco más a lo que sería realmente un despliegue y un flujo CI/CD en producción de manera controlada y en un entorno seguro, lo cual me ayudará y nos ayudará a futuro a comprender de manera más sencilla conceptos, herramientas, flujos y el cómo funciona realmente un flujo CI/CD en producción.

### Reflexión individual — Benjamín González Araya

A partir de esta evaluación logre comprender y aprender nuevamente un poco más acerca de las herramientas y buenas practicas del area DevOps y del flujo CI/CD, esta evaluación me permitio desplegar en Kubernetes y poder comprender de mejor manera conceptos, herramientas, flujos y el como funciona realmente un flujo CI/CD en producción, levantar y poder leer logs de manera sencilla, ademas de poder configurar alertas y dashboards para monitorear el servicio, lo cual es fundamental a la hora de desplegar en producción, permitiendo tener una mejor visión y control sobre el servicio.

Aunque surgieron problemas durante el desarrollo de la misma como la falta de tiempo, compatibilidad con proyecto capstone y la más reciente falta de créditos en AWS Academy, se logró completar el objetivo de la evaluación y aprender un poco más de todo lo que se puede hacer con todas estas herramientas y flujos.

## Uso de inteligencia artificial y referencias

Para consultas técnicas de configuración de Kubernetes, observabilidad y depuración del flujo en GitHub Actions se utilizó *Gemini 2.5 Pro* (Google, 2026) y, en la etapa previa de EP2, *GitHub Copilot* (GitHub, 2026). Además se usó *Claude Opus 5.5* (Anthropic, 2026) para revisar el repositorio contra la pauta de la EP3 y redactar la documentación de las reglas de protección de ramas, siguiendo la guía de uso ético de Bibliotecas Duoc UC (2025).

- Anthropic. (2026). *Claude Opus 5.5* (versión de noviembre) [Modelo Grande de Lenguaje]. <https://claude.ai/>
- Bibliotecas Duoc UC. (2025). *Uso ético de la inteligencia artificial: cita y referencia en APA*. <https://bibliotecas.duoc.cl/ia>
- GitHub. (2026). *GitHub Copilot* (versión de noviembre) [Modelo Grande de Lenguaje]. <https://github.com/features/copilot>
- Google. (2026). *Gemini 2.5 Pro* (versión de noviembre) [Modelo Grande de Lenguaje]. <https://gemini.google.com/>
