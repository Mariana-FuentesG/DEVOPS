# Pagos — Microservicio de TicketWave

Microservicio REST para administrar pagos del caso TicketWave. La aplicación
usa Spring Boot, Java 25, Maven, Spring Data JPA y una base H2 en memoria.

## Tecnologías

| Componente | Tecnología |
|---|---|
| Aplicación | Spring Boot 4.0.10 |
| Lenguaje | Java 25 |
| Persistencia | Spring Data JPA + H2 |
| Documentación | springdoc OpenAPI, Swagger UI y ReDoc |
| Pruebas | JUnit, Mockito, MockMvc y Cucumber |
| Cobertura | JaCoCo con mínimo de 100% de líneas |
| Entrega | Docker, Docker Compose y GitHub Actions |

## Ejecución local

Requisitos: JDK 25, Maven 3.9 o superior y, para contenedores, Docker Compose.

```bash
mvn spring-boot:run
```

La aplicación queda disponible en `http://localhost:8080`. El puerto puede
cambiarse con `PORT`.

## API

| Método | Ruta | Resultado |
|---|---|---|
| GET | `/api/pagos` | Lista pagos |
| GET | `/api/pagos/{id}` | Obtiene un pago o responde 404 |
| POST | `/api/pagos` | Crea un pago y responde 201 |
| PUT | `/api/pagos/{id}` | Actualiza un pago |
| DELETE | `/api/pagos/{id}` | Elimina un pago y responde 204 |

También están disponibles:

- Página de presentación: `/`
- Swagger UI: `/swagger-ui/index.html`
- OpenAPI YAML: `/v3/api-docs.yaml`
- ReDoc: `/redoc.html`
- Consola H2: `/h2-console`

## Evidencias de la EP2

### IE1 — Contenedores

El [Dockerfile](Dockerfile) utiliza dos etapas: Maven para compilar y una
imagen JRE separada para ejecutar. La imagen final:

- No incluye el código fuente ni las dependencias de Maven.
- Ejecuta con el usuario no privilegiado `app`.
- Expone un `HEALTHCHECK` contra la página raíz.
- Usa `.dockerignore` para no enviar artefactos, documentación ni metadatos de
  Git al contexto de construcción.

Construcción y ejecución local:

```bash
docker build -t duoc/casoejemplo-pagos:local .
docker run --rm -p 8080:8080 duoc/casoejemplo-pagos:local
```

### IE2 — Pruebas automatizadas

El job `test` ejecuta `mvn verify`, por lo que corre las pruebas unitarias,
MockMvc, Cucumber y la regla de cobertura JaCoCo. El pipeline se detiene si una
prueba falla o si la cobertura queda bajo el 100% configurado en Maven.

```bash
mvn test
mvn verify
```

Los reportes se publican como artefacto de GitHub Actions, incluso cuando una
prueba falla, para facilitar la revisión.

### IE3 — Seguridad y escalabilidad

- `.github/dependabot.yml` revisa semanalmente las dependencias Maven y las
  acciones de GitHub.
- El job `security` ejecuta Snyk con `--severity-threshold=high` y
  `--fail-on=upgradable`. Un hallazgo alto o crítico con actualización
  disponible hace fallar el job; los avisos sin parche publicado se informan.
- El secreto requerido es `SNYK_TOKEN`, configurado en los secretos del
  repositorio.
- Compose define dos réplicas como referencia de escalabilidad, límites de
  CPU/memoria y reinicio automático.

La ejecución de Snyk no usa credenciales en el código. Las actualizaciones de
Dependabot deben revisarse antes de fusionarse. La imagen runtime usa una base
Alpine mínima y ejecuta la aplicación como `app`.

### IE4 — Despliegue y trazabilidad

El workflow [pipeline.yml](.github/workflows/pipeline.yml) ejecuta los jobs en
este orden:

```text
test + security -> build -> deploy
```

La imagen se etiqueta con `${GITHUB_SHA}`, de modo que cada ejecución queda
vinculada al commit que la originó. El job `deploy` levanta Docker Compose en el
runner, espera la disponibilidad del servicio, verifica HTTP dentro de un
contenedor saludable y finalmente apaga el entorno simulado.

### IE5 — Orquestación

El [docker-compose.yml](docker-compose.yml) define:

- Healthcheck del servicio.
- Reinicio automático con `unless-stopped`.
- Dos réplicas declaradas y límites de CPU/memoria.
- Tag configurable mediante `IMAGE_TAG`.
- Puerto configurable mediante `PORT`.

```bash
IMAGE_TAG=local PORT=8080 docker compose up --build
docker compose down
```

Para demostrar dos réplicas reales detrás del mismo puerto, usa Docker Swarm:

```bash
docker swarm init
docker stack deploy --compose-file docker-compose.yml pagos
docker service ls
docker service ps pagos_pagos-svc
curl --fail http://localhost:8080/
docker stack rm pagos
```

El workflow automatiza estos pasos. Después de desplegar, espera `2/2`
réplicas y sus healthchecks, y verifica HTTP dentro de un contenedor saludable
para evitar depender del routing mesh del runner de GitHub. Las opciones
`deploy.replicas`, `resources`, `restart_policy` y `update_config` se aplican
al desplegar como stack. En Compose local se mantiene una instancia para evitar
conflictos al publicar el puerto 8080.

## Evidencias de la EP3

La Evaluación Parcial 3 extiende la base de EP2 **sin reemplazar ni desactivar** ninguno de los controles previos. El detalle técnico y las plantillas de registro se encuentran en [docs/05_Observabilidad_y_EP3.md](docs/05_Observabilidad_y_EP3.md).

### Endpoints de observabilidad incorporados (IE1)

- Salud general y probes Kubernetes: `/actuator/health`, `/actuator/health/readiness`, `/actuator/health/liveness`
- Métricas en formato Prometheus: `/actuator/prometheus` (etiqueta `application="pagos-svc"`, CPU, memoria JVM, requests HTTP y errores 5xx)
- Logs estructurados en salida estándar (ISO-8601) recolectados por Kubernetes / OpenShift (`oc logs -l app=pagos-svc`)

Verificación local rápida del stack completo con Prometheus + Pushgateway + Grafana:

```bash
docker compose -f docker-compose.yml -f monitoring/docker-compose.observability.yml up -d --build
curl http://localhost:8080/actuator/health
curl http://localhost:8080/actuator/prometheus | head -n 20
```

### Despliegue orquestado en Kubernetes Cloud (IE2)

- Manifiestos versionados en `k8s/` (`deployment.yaml`, `service.yaml`, `route.yaml`, `hpa.yaml`) y stack de observabilidad integrado en `k8s/monitoring/` (`prometheus-config.yaml`, `prometheus.yaml`, `pushgateway.yaml`, `grafana.yaml`).
- El job `deploy-cloud` de [pipeline.yml](.github/workflows/pipeline.yml) construye y publica la imagen en **GitHub Container Registry (`ghcr.io`)**, aplica automáticamente los manifiestos con `kubectl apply` en **Red Hat OpenShift Developer Sandbox** (Kubernetes en la nube), verifica `/actuator/health` y `/actuator/prometheus` por HTTPS público y empuja cobertura y tiempo de despliegue al Pushgateway.

### Dashboard versionado con las 4 métricas clave (IE3)

- Dashboard Grafana versionado como código en [monitoring/grafana-dashboard.json](monitoring/grafana-dashboard.json), aprovisionado automáticamente como ConfigMap (`grafana-dashboard-ep3`) por el pipeline junto con el datasource de Prometheus.
- Métricas integradas: **tiempo de despliegue** (`pagos_cicd_deploy_duration_seconds`), **cobertura de pruebas** (`pagos_cicd_test_coverage_percent`), **uso de CPU y memoria** (`process_cpu_usage`, `jvm_memory_used_bytes`) y **errores 5xx / disponibilidad** (`http_server_requests_seconds_count`, `up`).

### Políticas de cumplimiento en 3 vías (IE5)

| Política | Herramienta | Verificación |
|---|---|---|
| Cobertura de pruebas al 100% | JaCoCo + JUnit + Cucumber | Job `test` (`mvn -B verify`) |
| Calidad y seguridad de código | SonarCloud Quality Gate | Job `sonarqube` (`-Dsonar.qualitygate.wait=true`) |
| Vulnerabilidades en dependencias y contenedor | Snyk SCA + Trivy + Dependabot | Jobs `security` (`high`) y `build` (`CRITICAL,HIGH`) |
| Auditoría de secretos, Dockerfile, K8s y dashboards | Script propio [audit/auditoria.sh](audit/auditoria.sh) | Job `audit` (`exit 1` ante incumplimiento) |
| Protección de ramas y entorno productivo | Flujo PR + `environment: production` en `pipeline.yml` (Branch Protection configurable por `admin`) | Integración por PR (`#6`, `#7`) y compuertas obligatorias sin `continue-on-error` |

### Enlaces en vivo verificados (OpenShift Sandbox + GitHub Actions)

- **App `pagos-svc`:** https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/api/pagos
- **Actuator Health:** https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/health
- **Métricas Prometheus (App):** https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/prometheus
- **Dashboard Grafana (4 métricas EP3):** https://grafana-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/d/pagos-ep3-dashboard/pagos-ticketwave-observabilidad-y-ci-cd-ep3
- **Prometheus UI (Targets + Alertas):** https://prometheus-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com
- **Pushgateway (Métricas CI/CD):** https://pushgateway-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com
- **SonarCloud Quality Gate:** https://sonarcloud.io/project/overview?id=benjamin1275_pagos-svc-ep3
- **Pipeline en verde (7/7 jobs):** https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46101661607
- **Demostración freno IE6 (PR #7 cerrado + Run en rojo con deploy `Skipped`):** https://github.com/Mariana-FuentesG/DEVOPS/pull/7 y https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46102264810

### Demostración del freno automático (IE6)

Ninguna compuerta crítica utiliza `continue-on-error: true`. Ante una falla de cobertura, Quality Gate, vulnerabilidad o secreto detectado por `audit/auditoria.sh`, el pipeline se detiene en rojo y omite (`Skipped`) los jobs `build`, `deploy` y `deploy-cloud`. La evidencia de ejecución fallida y su posterior corrección se documenta en [docs/05_Observabilidad_y_EP3.md](docs/05_Observabilidad_y_EP3.md).

## Documentación adicional

- [Resumen](docs/00_Resumen.md)
- [Arquitectura](docs/01_Arquitectura.md)
- [API](docs/02_API.md)
- [Pruebas](docs/03_Pruebas.md)
- [Despliegue](docs/04_Despliegue.md)
- [Observabilidad, Kubernetes Cloud y Cumplimiento (EP3)](docs/05_Observabilidad_y_EP3.md)

## Uso de inteligencia artificial

En EP2 se utilizó GitHub Copilot como apoyo para revisar requisitos, proponer estructura del pipeline y resolver incidencias técnicas.
En EP3 se utilizó asistencia de IA (Antigravity / Gemini) exclusivamente como apoyo para estructurar archivos técnicos de infraestructura (`k8s/`, `monitoring/`, `audit/`), validar configuraciones de GitHub Actions y revisar brechas frente a la pauta, siguiendo las directrices de uso ético de IA de Duoc UC (https://bibliotecas.duoc.cl/ia). Toda configuración generada fue revisada, ejecutada y validada por el equipo, y las justificaciones técnicas, decisiones basadas en datos, conclusiones y reflexiones individuales son redactadas íntegramente por los estudiantes sin apoyo de IA.

## Reflexiones individuales

### Reflexión de Benjamin Gonzalez Araya (EP2)

A partir de esta evaluación logre aprender un poco más acerca de las herramientas y buenas practicas
en el area DevOps, aprendí herramientas nuevas como Snyk, logre entender mejor el flujo ci/cd del actions en github,
la asignación de recursos a la hora de configurar un archivo docker, y siempre aprendiendo de cada falla,
error y problema que iba apareciendo. Mi contribución directa al proyecto fue configurar archivos docker, archivos .yaml
para el flujo de github actions, testeo, integración de snyk, entre otros.

### Reflexión de Benjamin Gonzalez Araya (EP3)

`[COMPLETAR POR BENJAMÍN — SIN IA: describir con tus propias palabras tu aprendizaje en EP3 (observabilidad, Kubernetes en la nube, métricas CI/CD, políticas de cumplimiento), tu contribución y las dificultades resueltas.]`

### Reflexión de Mariana Fuentes Gonzalez (EP2 / EP3)

`[COMPLETAR POR MARIANA — SIN IA: describir con tus propias palabras tu aprendizaje, tu contribución al proyecto y las dificultades que resolviste.]`
