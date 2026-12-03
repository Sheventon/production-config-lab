# Monitoring: обзор и три эксперимента

Prometheus собирает реальные метрики Actuator/Micrometer и kube-state-metrics, Grafana автоматически читает provisioned dashboards. Dashboard JSON: `infra/charts/monitoring/files/dashboards/`. История Prometheus после миграции хранится в `prometheus-data` PVC с retention 24h/512MB; прежняя история в emptyDir не переносится. Grafana PVC сохраняется. Внешние уведомления не настроены, scraping 5s оставлен для короткого локального live demo.

| Dashboard UID | Панелей | Назначение |
|---|---:|---|
| lab-overview | 5 | доступность, RPS, ошибки, latency, heap |
| lab-gitops | 5 | max heap, memory limit, replicas, JVM uptime, HTTP errors |
| lab-config | 7 | эффективный timeout, attempts, revision, latency, реальный traffic/outcome, uptime |
| lab-flags | 6 | флаг, orders, p95, обработка, backlog, ожидание DB connection |

Полный набор PromQL хранится в самих JSON. Никаких имитаций данных, `vector(0)` для скрытия отсутствующей телеметрии или фиксированного требования к типам панелей. Отсутствие запросов может дать No data; проверка конкретной traffic-dependent метрики требует соответствующей активной нагрузки. Объективные identity/delivery/reconciliation доказательства находятся в artifacts, а не в дублирующих панелях. Аннотации Git/Bus/flag различают наблюдение и точное подтверждение управляющего действия. Метрики backlog считываются реже, flag polling сохраняется.

`CASE=2 python3 scripts/monitoring/check.py <fresh-run-id> [epoch]` (или CASE=1/3; без CASE проверяются provisioning и постоянно доступные gauges) проверяет provisioning, targets, datasource и выполняет реальные запросы. Не выдавать проверку без трафика за проверку всех кейсов. Визуальный review Grafana остаётся отдельной ручной проверкой.
