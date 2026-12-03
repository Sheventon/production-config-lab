# Карта реального показа · этап10

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


Все перечисленные файлы существуют в текущем дереве. Seed — bootstrap source; изменение на сцене делается в live clone. Наличие файла не подтверждает его runtime поведение: результаты и незакрытый GUI/human gate — [AC](ACCEPTANCE_CRITERIA.md), [results](results.md). Audit путей/символов — `artifacts/v3-phase10/review/code-map.json`.

## Live repositories

| Рабочий clone | Origin/main | Кто читает |
|---|---|---|
| `/Users/antonseverda/IdeaProjects/production-config-lab/.lab/repos/gitops-demo` | https://github.com/Sheventon/production-config-gitops.git | Argo CD, anonymous HTTPS |
| `/Users/antonseverda/IdeaProjects/production-config-lab/.lab/repos/config-demo` | https://github.com/Sheventon/production-config-properties.git | Config Server/JGit, anonymous HTTPS |

GitOps live files: [overlay](../.lab/repos/gitops-demo/overlays/prod/kustomization.yaml), [Deployment](../.lab/repos/gitops-demo/base/deployment.yaml). Config live file: [production-config-demo-prod.yml](../.lab/repos/config-demo/production-config-demo-prod.yml). Обычные diff/add/commit/push в этих clones используют локальный scoped credential helper. PAT только host. [repo-seeds](../repo-seeds/) — шаблоны bootstrap, не live edit.

## Case1 · 6 файлов, от Git до actual heap

| Открыть по порядку | Символ/настройка и смысл |
|---|---|
| [Argo Application](../infra/bootstrap/argo-application.yaml) | Application `source.repoURL`, main, `syncPolicy.automated`, `PruneLast=true` |
| [Argo values](../infra/charts/argo-cd-values.yaml) | `timeout.reconciliation` — polling лаборатории |
| [Live overlay](../.lab/repos/gitops-demo/overlays/prod/kustomization.yaml) | `configMapGenerator.literals`, JAVA_TOOL_OPTIONS256m→512m; hash меняет Pod template |
| [Live Deployment](../.lab/repos/gitops-demo/base/deployment.yaml) | envFrom.configMapRef; memory512Mi→1Gi; replicas2, surge1/unavailable0; probes/grace |
| [PodIdentity.java](../apps/demo-app/src/main/java/com/example/configdemo/config/PodIdentity.java) | `maxHeapBytes()` → Runtime.maxMemory, `jvmStartedAt()` → MXBean |
| [observation.sh](../scripts/case1/observation.sh) | `observe_rollout()`, `assert_pairs_replaced()` — обе новые UID/JVM, прежний imageID, Ready/prune/drain |

Запуск `make demo CASE=1`. По приглашению изменить два YAML и выполнить обычный Git push. [manual.sh](../scripts/case1/manual.sh) наблюдает SHA и rollout, [rollout.sh](../scripts/case1/rollout.sh) проверяет две новые JVM и прежний imageID. [Grafana lab-gitops](http://127.0.0.1:13000/d/lab-gitops?kiosk).

## Case2 · 7 файлов, от remote YAML до конкретного GET

| Открыть по порядку | Символ/настройка и смысл |
|---|---|
| [ConfigServerApplication.java](../apps/config-server/src/main/java/com/example/configserver/ConfigServerApplication.java) | `@EnableConfigServer`, infra main |
| [Server YAML](../apps/config-server/src/main/resources/application.yml) | public GitHub backend/main; Bus AMQP destination; required operator token |
| [Client prod YAML](../apps/demo-app/src/main/resources/application-prod.yml) | required import, уникальный bus.id по POD_UID; startup read timeout override15s принадлежит GitOps |
| [Live policy YAML](../.lab/repos/config-demo/production-config-demo-prod.yml) | revision+1, read-timeout4s→1s, max-attempts2→1; остальные поля сохраняются |
| [StatusPolicyCandidate.java](../apps/demo-app/src/main/java/com/example/configdemo/config/StatusPolicyCandidate.java) | `@RefreshScope`, `read()` связывает полный validated StatusPolicy, проверяет remote origin/overrides |
| [EffectiveStatusPolicy.java](../apps/demo-app/src/main/java/com/example/configdemo/config/EffectiveStatusPolicy.java) | `snapshot()`, `applyRefresh()`, atomic immutable state, LKG/revision/duplicate |
| [PaymentStatusService.java](../apps/demo-app/src/main/java/com/example/configdemo/status/PaymentStatusService.java) | `lookup()`, `attempt()` — один snapshot/Request.Options на все bounded GET attempts, singleton transport |

Запуск `make demo CASE=2`. [demo.sh](../scripts/case2/demo.sh) управляет k6 и WireMock, наблюдает Git и обе JVM. После Git push выполнить [case2-config.http](../http/case2-config.http) по приглашению. [LocalBusRefreshFilter.java](../apps/config-server/src/main/java/com/example/configserver/LocalBusRefreshFilter.java) защищает стандартный Bus endpoint. [flow.sh](../scripts/case2/flow.sh) содержит HTTP-пробы, автоматическую смену policy и проверки LKG. [Grafana lab-config](http://127.0.0.1:13000/d/lab-config?kiosk) показывает Git push и Bus Refresh отдельными аннотациями.

## Case3 · 7 файлов, от PUT до SQL

| Открыть по порядку | Символ/настройка и смысл |
|---|---|
| [003-feature-flags.sql](../apps/demo-app/src/main/resources/db/changelog/003-feature-flags.sql) | одна строка report-generation-enabled; orders/pending index/summary — соседняя [002-orders.sql](../apps/demo-app/src/main/resources/db/changelog/002-orders.sql) |
| [FeatureFlagService.java](../apps/demo-app/src/main/java/com/example/configdemo/flags/FeatureFlagService.java) | `get()`, `set()` — JPA lock/version, idem PUT, DB clock, возврат после commit |
| [FeatureFlagCache.java](../apps/demo-app/src/main/java/com/example/configdemo/flags/FeatureFlagCache.java) | `poll()`, `state()` — local immutable snapshot,3s poll/15s stale, unknown/cold/stale OFF; failure не продлевает freshness |
| [ReportGenerationJob.java](../apps/demo-app/src/main/java/com/example/configdemo/report/ReportGenerationJob.java) | `execute()`, `stop()` — check/admission под коротким monitor, SQL вне него, один batch/JVM, drain |
| [ReportService.java](../apps/demo-app/src/main/java/com/example/configdemo/report/ReportService.java) | `generateNextBatch()` — @Transactional claim/SKIP LOCKED→aggregate/upsert→mark; bounds/rollback; metrics только после возврата proxy |
| [FeatureFlagController.java](../apps/demo-app/src/main/java/com/example/configdemo/flags/FeatureFlagController.java) | protected GET/PUT, record Update/validation |
| [case3-flags.http](../http/case3-flags.http) | actual authorized PUT false/true; private environment operatorToken |

Запуск `make demo CASE=3`. [run.sh](../scripts/case3/run.sh) готовит backlog, запускает нагрузку и измеряет окна ON/OFF/ON. По приглашению выполнить [case3-flags.http](../http/case3-flags.http). [summarize.py](../scripts/case3/summarize.py) отдельно сохраняет функциональный результат и измеренный эффект. [Grafana lab-flags](http://127.0.0.1:13000/d/lab-flags?kiosk).

## От instrumentation к графику

[DemoMeters](../apps/demo-app/src/main/java/com/example/configdemo/observability/DemoMeters.java), cache/job и [DiagnosticsController](../apps/demo-app/src/main/java/com/example/configdemo/observability/DiagnosticsController.java) → actual per-Pod `/actuator/prometheus`/protected state → [Prometheus SD](../infra/charts/lab-core/files/prometheus.yml) → [dashboard JSON](../infra/charts/monitoring/files/dashboards/) → [Overview](http://127.0.0.1:13000/d/lab-overview?kiosk). Datasource [UID prometheus](../infra/charts/monitoring/files/datasource.yaml), [provider/folder config-lab](../infra/charts/monitoring/files/provider.yaml). Definitions/PromQL — [metrics](metrics.md).

## Вспомогательные файлы

[release.sh](../scripts/release.sh) собирает образы, публикует их по digest и продвигает ссылку в GitOps. [registry.sh](../scripts/lib/registry.sh) задаёт loopback Registry и `hosts.toml`, [registry-node.sh](../scripts/lib/registry-node.sh) включает пустой CRI config path при согласованной миграции. [bootstrap.sh](../scripts/bootstrap.sh) применяет инфраструктуру и ждёт Argo. [local-access.sh](../scripts/lib/local-access.sh) выбирает loopback NodePort или port-forward, [pause.sh](../scripts/lib/pause.sh) хранит и проверяет ID контейнеров при stop/start.

[Makefile](../Makefile) → существующие case helpers. [lab.sh](../scripts/lib/lab.sh) — dedicated context/CA; [e2e.sh](../scripts/e2e.sh) —1→2→3 и identity boundaries; [reset.sh](../scripts/reset.sh) — baseline без seed/data deletion; [ports.sh](../scripts/ports.sh) — port_healthy()/keep_forward(), owned loopback supervisors; [annotations.sh](../scripts/lib/annotations.sh) — native scoped markers + truthful timeline fallback; [load-report.py](../scripts/load-report.py) — actual k6/error/drop/expected Pod coverage. [build catalog](../gradle/libs.versions.toml), [Dockerfile](../apps/demo-app/Dockerfile) и [strict locks](../apps/demo-app/gradle.lockfile) — startup basis. Public walkthrough не обязан читать все helpers; они доступны для вопросов о доказательствах.


Stage10 bounded helper fixes: [ports.sh](../scripts/ports.sh) — port_healthy/keep_forward проверяют actual health, не только живой kubectl; [reconcile.sql](../scripts/case3/reconcile.sql) — verification count/sum/drift одним scan сохранённой orders history, timeout8s. [PostgreSQL regression](../scripts/tests/reconcile.sh) использует session-local temporary tables/rollback; business transaction SQL ReportService не менялся. Обе проблемы обнаружены actual rehearsal/repeat, failed evidence сохранена.
