# Pagos — Microservicio de TicketWave

Microservicio REST para administrar pagos del caso TicketWave. La aplicación
usa Spring Boot, Java 25, Maven, Spring Data JPA y una base H2 en memoria.

## Tecnologías

| Componente | Tecnología |
| --- | --- |
| Aplicación | Spring Boot 4.0.10 |
| Lenguaje | Java 25 |
| Persistencia | Spring Data JPA + H2 |
| Documentación | springdoc OpenAPI, Swagger UI y ReDoc |
| Pruebas | JUnit, Mockito, MockMvc y Cucumber |
| Cobertura | JaCoCo con mínimo de 100% de líneas |
| Entrega | Docker, Docker Compose, GitHub Actions y OpenShift (Kubernetes) |
| Observabilidad | Spring Boot Actuator, Prometheus, Pushgateway y Grafana |

## Ejecución local

Requisitos: JDK 25, Maven 3.9 o superior y, para contenedores, Docker Compose.

```bash
mvn spring-boot:run
```

La aplicación queda disponible en `http://localhost:8080`. El puerto puede
cambiarse con `PORT`.

## API

| Método | Ruta | Resultado |
| --- | --- | --- |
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

La Evaluación Parcial 3 suma sobre lo construido en EP2 manteniendo todos los controles anteriores activos. El detalle del pipeline, las decisiones técnicas y las capturas de ejecución están en [docs/05_Observabilidad_y_EP3.md](docs/05_Observabilidad_y_EP3.md).

### Observabilidad incorporada (IE1)

- Salud y probes de Kubernetes: `/actuator/health`, `/actuator/health/readiness` y `/actuator/health/liveness`.
- Métricas para Prometheus: `/actuator/prometheus` (con la etiqueta `application="pagos-svc"`, CPU, memoria JVM, requests HTTP y errores 5xx).
- Logs con marca de tiempo ISO-8601 en salida estándar, consultables en OpenShift con `oc logs -l app=pagos-svc`.

Para probar el stack local con Prometheus, Pushgateway y Grafana:

```bash
docker compose -f docker-compose.yml -f monitoring/docker-compose.observability.yml up -d --build
curl http://localhost:8080/actuator/health
curl http://localhost:8080/actuator/prometheus | head -n 20
```

### Despliegue en Kubernetes en la nube (IE2)

- Manifiestos versionados en `k8s/` (`deployment.yaml`, `service.yaml`, `route.yaml`, `hpa.yaml`) junto con el stack de monitoreo en `k8s/monitoring/` (`prometheus-config.yaml`, `prometheus.yaml`, `pushgateway.yaml`, `grafana.yaml`).
- El job `deploy-cloud` en [pipeline.yml](.github/workflows/pipeline.yml) publica la imagen en GitHub Container Registry (`ghcr.io`), aplica los manifiestos con `kubectl apply` en Red Hat OpenShift Developer Sandbox, comprueba `/actuator/health` y `/actuator/prometheus` por HTTPS y envía cobertura y tiempo de despliegue al Pushgateway.

### Dashboard con las 4 métricas clave (IE3)

- El panel de Grafana está versionado en [monitoring/grafana-dashboard.json](monitoring/grafana-dashboard.json) y el pipeline lo carga como ConfigMap (`grafana-dashboard-ep3`).
- Incluye tiempo de despliegue (`pagos_cicd_deploy_duration_seconds`), cobertura de pruebas (`pagos_cicd_test_coverage_percent`), uso de CPU y memoria (`process_cpu_usage`, `jvm_memory_used_bytes`) y errores 5xx junto a disponibilidad (`http_server_requests_seconds_count`, `up`).

### Políticas de cumplimiento (IE5)

| Política | Herramienta | Verificación |
| --- | --- | --- |
| Cobertura de pruebas al 100% | JaCoCo + JUnit + Cucumber | Job `test` (`mvn -B verify`) |
| Calidad y seguridad de código | SonarCloud Quality Gate | Job `sonarqube` (`-Dsonar.qualitygate.wait=true`) |
| Vulnerabilidades en dependencias e imagen | Snyk SCA + Trivy + Dependabot | Jobs `security` (`high`) y `build` (`CRITICAL,HIGH`) |
| Secretos, Dockerfile, K8s y dashboard | Script propio [audit/auditoria.sh](audit/auditoria.sh) | Job `audit` (`exit 1` si encuentra fallas) |
| Flujo de ramas protegido | GitHub Ruleset *Proteccion main y develop (EP3 IE5)* + `environment: production` | `main` y `develop` exigen Pull Request con 1 aprobación, conversaciones resueltas y los 5 checks en verde (`test`, `audit`, `security`, `sonarqube`, `build`); se bloquean force push y borrado de rama |

### Enlaces en vivo (OpenShift Sandbox y GitHub Actions)

- Página web `pagos-svc`: <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/>
- Swagger UI: <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/swagger-ui/index.html>
- API REST (`/api/pagos`): <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/api/pagos>
- Actuator Health: <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/health>
- Métricas Prometheus: <https://pagos-svc-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/actuator/prometheus>
- Dashboard Grafana: <https://grafana-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com/d/pagos-ep3-dashboard/pagos-ticketwave-observabilidad-y-ci-cd-ep3>
- Prometheus UI (targets y alertas): <https://prometheus-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com>
- Pushgateway: <https://pushgateway-b-gonzalez5-dev.apps.rm2.thpm.p1.openshiftapps.com>
- SonarCloud: <https://sonarcloud.io/project/overview?id=benjamin1275_pagos-svc-ep3>
- Ejecución completa en verde (7/7 jobs): <https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46101661607>
- Prueba de freno IE6 por seguridad (PR `#7` cerrado y ejecución en rojo): <https://github.com/Mariana-FuentesG/DEVOPS/pull/7> y <https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46102264810>
- Prueba de freno IE6 por calidad (PR `#24`, cobertura 92% < 100%): <https://github.com/Mariana-FuentesG/DEVOPS/pull/24> y <https://github.com/Mariana-FuentesG/DEVOPS/actions/runs/46171939406>

### Freno automático del pipeline (IE6)

Ninguna compuerta usa `continue-on-error: true`. Si falla la cobertura, SonarCloud, Snyk, Trivy o `audit/auditoria.sh`, el pipeline se detiene en rojo y deja `build`, `deploy` y `deploy-cloud` en `Skipped`. Se demostraron dos casos: una falla de seguridad (secreto ficticio, PR `#7`) y una falla de calidad (funcionalidad sin pruebas que baja la cobertura a 92%, PR `#24`). El detalle está en [docs/05_Observabilidad_y_EP3.md](docs/05_Observabilidad_y_EP3.md).

## Documentación adicional

- [Resumen](docs/00_Resumen.md)
- [Arquitectura](docs/01_Arquitectura.md)
- [API](docs/02_API.md)
- [Pruebas](docs/03_Pruebas.md)
- [Despliegue](docs/04_Despliegue.md)
- [Observabilidad, Kubernetes Cloud y Cumplimiento (EP3)](docs/05_Observabilidad_y_EP3.md)

## Uso de inteligencia artificial

En EP2 se utilizó *GitHub Copilot* (GitHub, 2026) como apoyo para revisar requisitos, proponer la estructura inicial del pipeline y resolver incidencias técnicas. En EP3 se consultó a *Gemini 2.5 Pro* (Google, 2026) para resolver dudas técnicas, revisar configuraciones de Kubernetes, Prometheus/Grafana y depurar errores del workflow en GitHub Actions. También se usó *Claude Opus 5.5* (Anthropic, 2026) para revisar el repositorio contra la pauta y documentar las reglas de protección de ramas, siguiendo las orientaciones de uso ético de Bibliotecas Duoc UC (2025). Todo el contenido técnico fue revisado y probado en ejecuciones reales, y las justificaciones, conclusiones y reflexiones individuales fueron escritas de forma propia.

## Reflexiones individuales

### Reflexión de Benjamin Gonzalez Araya (EP2)

A partir de esta evaluación logre aprender un poco más acerca de las herramientas y buenas practicas
en el area DevOps, aprendí herramientas nuevas como Snyk, logre entender mejor el flujo ci/cd del actions en github,
la asignación de recursos a la hora de configurar un archivo docker, y siempre aprendiendo de cada falla,
error y problema que iba apareciendo. Mi contribución directa al proyecto fue configurar archivos docker, archivos .yaml
para el flujo de github actions, testeo, integración de snyk, entre otros.

### Reflexión de Benjamin Gonzalez Araya (EP3)

A partir de esta evaluación logre comprender y aprender nuevamente un poco más acerca de las herramientas y buenas practicas del area DevOps y del flujo CI/CD, esta evaluación me permitio desplegar en Kubernetes y poder comprender de mejor manera conceptos, herramientas, flujos y el como funciona realmente un flujo CI/CD en producción, levantar y poder leer logs de manera sencilla, ademas de poder configurar alertas y dashboards para monitorear el servicio, lo cual es fundamental a la hora de desplegar en producción, permitiendo tener una mejor visión y control sobre el servicio.

Aunque surgieron problemas durante el desarrollo de la misma como la falta de tiempo, compatibilidad con proyecto capstone y la más reciente falta de créditos en AWS Academy, se logró completar el objetivo de la evaluación y aprender un poco más de todo lo que se puede hacer con todas estas herramientas y flujos.

> Nota: la Evaluación Parcial N°3 fue desarrollada de forma individual por Benjamín González Araya sobre el repositorio heredado de EP2 (`Mariana-FuentesG/DEVOPS`) para mantener el historial del proyecto.

## Referencias

- Anthropic. (2026). *Claude Opus 5.5* (versión de noviembre) [Modelo Grande de Lenguaje]. <https://claude.ai/>
- Bibliotecas Duoc UC. (2025). *Uso ético de la inteligencia artificial: cita y referencia en APA*. <https://bibliotecas.duoc.cl/ia>
- GitHub. (2026). *GitHub Copilot* (versión de noviembre) [Modelo Grande de Lenguaje]. <https://github.com/features/copilot>
- Google. (2026). *Gemini 2.5 Pro* (versión de noviembre) [Modelo Grande de Lenguaje]. <https://gemini.google.com/>
