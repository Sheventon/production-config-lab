# Реальные метрики и Grafana · этапы08/10

Prometheus scrape/evaluation каждые 5s, timeout 3s. Две JVM — два отдельных target с namespace/pod labels. Readiness не скрывает failed target. Точные scrape/rule definitions: `infra/charts/lab-core/files/prometheus.yml`, `alerts.yml`. Datasource UID `prometheus`, folder UID `config-lab`, пять provisioned JSON: `infra/charts/monitoring/files/dashboards/`. Сохранённые запросы и actual responses: `artifacts/v3-phase08/monitoring/panels.json`, raw exporter text по Pod рядом.

| Метрика | Фактическая семантика |
|---|---|
| http_server_requests_seconds_{bucket,sum,count} | Реальный HTTP timer, uri template/method/status; Actuator и admin тоже входят в общий HTTP RPS. Order panel фильтрует POST /api/orders, 201. |
| demo_jvm_max_heap_bytes | Runtime.maxMemory; на текущем G1 Xmx256m фактически 259522560 bytes / 247.5MiB. Не подменяется заданным Xmx. |
| process_start_time_seconds / process_uptime_seconds | Actual JVM/process continuity. UID/image_id — KSM inventory и защищённый per-Pod state, не custom labels. |
| jvm_memory_used_bytes / jvm_gc_pause_seconds_{count,sum} | Actual heap/GC. GC timer экспортируется как summary; bucket отсутствует, GC p95 не вычисляется. HTTP, status, orders, batch и Hikari acquire имеют реальные histogram buckets. |
| tomcat_threads_busy_threads/current_threads | Actual MBean registry; включена в приложении. |
| demo_status_requests_total{outcome=KNOWN\|UNKNOWN} | Завершённая read-only операция. UNKNOWN/202 явно отличается от KNOWN/200. |
| demo_status_request_duration_seconds_* | Вся операция со всеми bounded attempts/backoff. |
| demo_status_attempts_total{outcome=SUCCESS\|TIMEOUT\|ERROR} | Реальные outbound GET; attempts/operation rate ratio во время перехода является оконным отношением, не per-request integer. |
| demo_status_inflight / read_timeout_seconds / max_attempts | Actual in-flight и effective immutable policy, не полученный Environment. |
| demo_config_effective_revision / refresh_generation / last_apply_timestamp_seconds | Effective snapshot, bounded source=config_server. Received revision/SHA отдельно в state; SHA не metric label. |
| demo_config_apply_total{source,outcome=SUCCESS\|REJECTED} / duplicates_total | Применения, отклонённые candidates и duplicate snapshots. |
| demo_orders_committed_total | Счётчик после commit HTTP order. SQL seed сюда не входит. Старое имя demo_orders_created_total исправлено синхронно с ТЗ: суффикс _created зарезервирован экспортером. |
| demo_order_duration_seconds_*{outcome=CREATED\|ERROR} | Фактическая service operation. HTTP duration включает весь REST путь и commit. |
| demo_report_batches_started_total | Реально допущенные batch attempts, включая последующие EMPTY. Не число nonempty batches. |
| demo_report_batches_completed_total{outcome=SUCCESS\|EMPTY\|ERROR} | Завершённые attempts: SUCCESS nonempty committed, EMPTY без строк, ERROR rollback/failure. |
| demo_report_batches_inflight / rows_processed_total | Actual admitted work; rows растёт только после proxy commit. |
| demo_report_batch_duration_seconds_* | Время транзакционного batch вызова. |
| demo_report_jobs_skipped_total{reason} | disabled/stale/uninitialized/unknown/shutdown/busy; bounded причины. |
| demo_report_backlog / backlog_errors_total | Периодический bounded count pending orders. Каждая JVM видит один global DB count: использовать max, никогда sum. При ошибке gauge NaN, не ложный ноль. |
| demo_flag_effective_enabled / cached_revision | Effective 0/1 с fail-safe OFF; revision неизвестна → NaN. OFF сам по себе не говорит о свежести. |
| demo_flag_last_sync_timestamp_seconds / cache_age_seconds | Только успешное чтение DB продлевает freshness. Age monotonic внутри JVM. Cold age NaN, не 0. |
| demo_flag_sync_total{outcome=SUCCESS\|ERROR} | Реальные poll outcomes. Ошибка не меняет last successful timestamp. |
| hikaricp_connections_active/pending/max | Реальный общий pool для orders/poll/jobs, max=4 на JVM. Pending gauge каждые 5s может пропустить короткие очереди. |
| hikaricp_connections_acquire_seconds_* | Реальный acquisition histogram; p95/mean поддерживают наблюдение contention, без выдуманных DB CPU series. |
| kube_deployment_*, kube_statefulset_*, kube_pod_* | Штатные KSM inventory/readiness/restarts/UID/image_id. KSM readiness не заменяет успешную транзакцию. |
| up{job=config-server\|rabbitmq\|...} | Реальный scrape availability. Config Server Actuator, RabbitMQ native exporter; readiness дополнительно из KSM. |
| demo_report_max_page_size | Baseline report limit 500; НЕ watcher-сигнал. Extra query требует source=configmap и в prod возвращает No data. |

Missing/stale series остаются No data/NaN. Единственный zero fallback — HTTP 5xx rate, привязанный к существующему HTTP counter (`0 * sum(rate(actual_http_count[1m]))`), когда свежие HTTP samples существуют, но 5xx никогда не было. Без HTTP samples fallback тоже пуст. Нет `or vector(0)`, fake series, UID/SHA/order labels в custom метриках. Совместный p95 вычисляется из суммы bucket rates по le (и pod для per-Pod), а не средним p95 JVM. Нулевой трафик даёт NaN latency; это не «0 ms».

Timestamp metrics seconds умножаются на 1000 только для Grafana dateTimeAsIso. Instant stat не берёт старое значение из 15-minute range. Time-series показывают реальную историю. Профили comparison и k6 offered/achieved/errors/drops — сохранённые k6 summary/evidence, не выдуманная Prometheus серия.

## Dashboards

| UID | URL при make ports | Главный экран |
|---|---|---|
| lab-overview | http://127.0.0.1:13000/d/lab-overview?kiosk | Ready/desired, HTTP RPS/5xx, actual heap; latency/replicas/outcomes |
| lab-gitops | http://127.0.0.1:13000/d/lab-gitops?kiosk | heap, available/desired, JVM age, errors; heap/availability/errors timeline |
| lab-config | http://127.0.0.1:13000/d/lab-config?kiosk | timeout/attempts/revision/inflight; full latency, attempts/operation, KNOWN/UNKNOWN |
| lab-flags | http://127.0.0.1:13000/d/lab-flags?kiosk | flag/inflight/committed RPS/cache age; order p95/rows/pool acquire p95 |
| lab-watcher | http://127.0.0.1:13000/d/lab-watcher?kiosk | INACTIVE в prod; configmap-source queries должны быть пустыми |

Диагностика свёрнута ниже: KSM UID/image ID, JVM start/restarts, revision/age, batch outcomes, global backlog, pool active/pending, infra. Argo sync/health проверяется в настоящем Argo UI (18443); exporter Argo в этот этап не добавлен. Отдельные единицы не смешиваются на оси.

## Events, permissions и fallback

`scripts/lib/annotations.sh` публикует native Grafana annotations с dashboardUID и tags config-lab/caseN/event. Git push — ack push, Bus Refresh — начало отдельного POST (HTTP code сохранён в receipt; время ack отдельно не снималось); их разделение видно в lab-config и Overview. Flag ON/OFF — ack admin PUT. Manual marker явно сообщает lag unknown. Fault и rollback подписаны. Timeline NDJSON записывается до HTTP; API failure сообщает BLOCKED, сохраняет событие и не прерывает уже выполненный Git/API action. Повторная публикация старого evidence должна сохранять исходный epoch и указывать replay, а не выдумывать новый момент действия.

Service account lab-annotations: org role None + folder Edit только config-lab, token в `.lab/config-lab/credentials/grafana-annotations-curl` (600). Org-wide annotation и service-account administration запрещены (403). Это OSS folder scope, не Enterprise custom annotation-only RBAC. Admin credential хранится отдельно; anonymous local Viewer только читает. Все host ports loopback, ingress отсутствует.

## Alerts

LabRabbitUnavailable: actual ready replicas < desired replicas в StatefulSet, for 15s. Проверка `RUN_ID=... scripts/monitoring/alert-cycle.sh` останавливает только Rabbit application внутри существующего Pod, ждёт firing в Prometheus и Alertmanager, вызывает start_app, ждёт recovery. EXIT trap восстанавливает приложение при сбое проверки. Лабораторный receiver — реальная UI/API без внешнего webhook/email. Дополнительно target down и flag age >15s. Missing entire KSM/sync series не считается healthy; их отсутствие видно в up/No data, отдельный absent-alert не заявлен.

## PromQL, используемый настоящими panels

Ниже — запросы из versioned JSON; namespace/pod variables выбираются из реального discovery.

### lab-config

Effective read timeout · per Pod

```promql
demo_status_read_timeout_seconds{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Maximum attempts · per Pod

```promql
demo_status_max_attempts{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Effective revision · per Pod

```promql
demo_config_effective_revision{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Status operations in flight

```promql
demo_status_inflight{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Status p95 · full operation incl. retry

```promql
histogram_quantile(0.95, sum by (le,pod) (rate(demo_status_request_duration_seconds_bucket{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m])))
```

Actual attempts per completed operation

```promql
sum by (pod) (rate(demo_status_attempts_total{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m])) / sum by (pod) (rate(demo_status_requests_total{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m]))
```

KNOWN / UNKNOWN · separate outcomes

```promql
sum by (pod,outcome) (rate(demo_status_requests_total{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m]))
```

### lab-flags

Effective flag · per Pod

```promql
demo_flag_effective_enabled{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Batches in flight · per Pod

```promql
demo_report_batches_inflight{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Committed orders / second

```promql
sum by (pod) (rate(demo_orders_committed_total{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m]))
```

Flag cache age · per Pod

```promql
demo_flag_cache_age_seconds{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Order HTTP p95 · successful commits

```promql
histogram_quantile(0.95, sum by (le,pod) (rate(http_server_requests_seconds_bucket{job="demo-app",namespace="$namespace",pod=~"$pod",uri="/api/orders",method="POST",status="201"}[1m])))
```

Committed background rows / second

```promql
sum by (pod) (rate(demo_report_rows_processed_total{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m]))
```

Pool acquire p95 · actual histogram

```promql
histogram_quantile(0.95, sum by (le,pod) (rate(hikaricp_connections_acquire_seconds_bucket{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m])))
```

### lab-gitops

Runtime.maxMemory · per Pod

```promql
demo_jvm_max_heap_bytes{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Available / desired replicas

```promql
kube_deployment_status_replicas_available{namespace="$namespace",deployment="production-config-demo"}
kube_deployment_spec_replicas{namespace="$namespace",deployment="production-config-demo"}
```

JVM age · per Pod

```promql
time() - process_start_time_seconds{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

HTTP 5xx / second

```promql
sum(rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod",status=~"5.."}[1m])) or (0 * sum(rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m])))
```

Actual JVM heap ceiling

```promql
demo_jvm_max_heap_bytes{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

Rollout availability

```promql
kube_deployment_status_replicas_available{namespace="$namespace",deployment="production-config-demo"}
kube_deployment_spec_replicas{namespace="$namespace",deployment="production-config-demo"}
kube_deployment_status_replicas_updated{namespace="$namespace",deployment="production-config-demo"}
```

HTTP 5xx / second

```promql
sum(rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod",status=~"5.."}[1m])) or (0 * sum(rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m])))
```

### lab-overview

Ready / desired replicas

```promql
kube_deployment_status_replicas_available{namespace="$namespace",deployment="production-config-demo"}
kube_deployment_spec_replicas{namespace="$namespace",deployment="production-config-demo"}
```

HTTP requests / second

```promql
sum(rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m]))
```

HTTP 5xx / second

```promql
sum(rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod",status=~"5.."}[1m])) or (0 * sum(rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m])))
```

Actual max heap · per Pod

```promql
demo_jvm_max_heap_bytes{job="demo-app",namespace="$namespace",pod=~"$pod"}
```

HTTP p95 · aggregated buckets per Pod

```promql
histogram_quantile(0.95, sum by (le,pod) (rate(http_server_requests_seconds_bucket{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m])))
```

Available / desired replicas

```promql
kube_deployment_status_replicas_available{namespace="$namespace",deployment="production-config-demo"}
kube_deployment_spec_replicas{namespace="$namespace",deployment="production-config-demo"}
```

HTTP outcomes · 202 is UNKNOWN

```promql
sum by (status) (rate(http_server_requests_seconds_count{job="demo-app",namespace="$namespace",pod=~"$pod"}[1m]))
```

### lab-watcher

INACTIVE in prod · Watcher is not installed

```promql

```

Watcher effective limit · No data expected

```promql
demo_report_max_page_size{source="configmap",namespace="$namespace",pod=~"$pod"}
```

Watcher revision · No data expected

```promql
demo_config_effective_revision{source="configmap",namespace="$namespace",pod=~"$pod"}
```

API verification принимает необязательный второй аргумент epoch: `scripts/monitoring/check.py <run-id> <epoch>`. Это явно сохранённое время настоящего sample traffic, не текущая нагрузка. Live target health проверяется сейчас; все panel queries/Grafana frames исполняются на одном sampleAtEpoch. Финальная проверка использует 1796235144 (10s до окончания второго k6), чтобы idle NaN p95 после нагрузки не выдавался за ошибку instrumentation. Без аргумента требуется текущий трафик.

## Этап09: load evidence и manual timestamps

caseN/load-report.json сохраняет offeredRate, plannedSeconds, measuredSeconds из k6 state, achievedRate, requests/checks/technicalErrorRate/droppedIterations. Case2 дополнительно KNOWN/UNKNOWN. Case1/3 local k6 points lab_pod_responses содержат response Pod UID; это только artifacts, не Prometheus custom labels и не remote write. Проверяется сумма всех points==HTTP count (truncation даёт FAIL) и наличие каждого expected UID, для case1 включая поколения change/rollback. Case2 k6-pod-coverage.json использует clientIp native WireMock journal только numeric k6 request IDs RUN_ID-iteration, исключая операторские probes; сравниваются два исходных UID/IP.

load-stop.json означает намеренный partial run, comparisonComplete=false; нельзя выдавать его за полный benchmark/E2E. Старые artifacts без UID points сохраняют podCoverage NOT RUN, не превращаются в новую PASS evidence. case3-results возвращает nonzero при FAIL visibilityCriterion, сохраняя functional и measured statuses отдельно. Manual T0 — actual marker, unknown ack lag; T2/T3 могут предшествовать marker, convergenceSeconds тогда не вычисляется. Все raw timelines и отдельные curl ack receipts сохраняются.


## Повторная проверка этапа10

Definitions и PromQL не менялись. Свежие raw exporter/state сохраняются в `artifacts/p10-raw/monitoring/`; stage10 query/render evidence и timestamps — `artifacts/v3-phase10/verification.json`. Реальный alert cycle — `artifacts/p10-alert/monitoring/alert-cycle/verification.json`. Проверка всех panels исполняется на sample mixed traffic отдельно от contention windows; этот профиль не включается в сравнительные RPS case3.

Основные панели config показывают effective timeout/attempts/revision как KPI; историю фактического применения даёт Diagnostics row и timestamp metric `demo_config_last_apply_timestamp_seconds`. Момент Git push и начало Bus HTTP request — разные annotations; первые/последние actual applies берутся из per-Pod state/timeline, не из положения marker. UI refresh5s и Prometheus scrape5s добавляют observation lag. Case1 capacity/UID/imageID подтверждаются state/KSM, не числом статических series.

История нескольких поколений Pod в last15m может удлинить legends; для публичного показа выбирать интервал текущего кейса и при необходимости конкретные actual Pods. Не скрывать unexpected replacement внутри hot interval. Automated negative/recovery test создаёт больше markers, чем основной manual маршрут. Скриншоты при первой загрузке могут содержать ещё не отрисованные charts; такой baseline capture не является presentation PASS. Итоговая visual evidence проверяется после реального render.

После OFF `rate(...[1m])` background rows ещё показывает предыдущее минутное окно и постепенно снижается. Прекращение новых batches подтверждают actual started/processed counters и inflight0 послеT4, а не мгновенное обнуление rate panel. Histogram p95 сглажен bucket/window; k6 exact observed p95 сравнивается отдельно в results.
