# Troubleshooting · core lab

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


| Симптом | Проверка и восстановление |
|---|---|
| preflight Java не25 | Указать JAVA_HOME на реальный JDK25; `"$JAVA_HOME/bin/java" -version`. PATH может содержать другую Java. |
| Context/CA guard отказал | Не обходить guard. Проверить dedicated `.lab/config-lab/kubeconfig` и `kind get clusters`; без сохранённого fingerprint не присоединять случайный cluster. |
| Reset «Load still active» | Дождаться предыдущего verify/smoke или `make load-stop` для owned Job. Затем новый RUN_ID/reset; не запускать mutating scenarios параллельно. |
| Git push401/403 | PAT600 Contents read/write только двух lab repo; проверить ordinary push через repo-local helper. Не логировать token, не force push. Dirty/ahead clone сначала изучить, не reset --hard. |
| Argo долго OutOfSync | Сравнить origin/main SHA, Application conditions, repo-server logs, GitHub DNS/TLS. Polling+rollout измеряются, не делать kubectl rollout restart вместо GitOps. |
| Config Git push не применился | Это ожидаемо до отдельного `case2-refresh`. После204 сравнить effective revision/actual HTTP обеих JVM, а не только received Environment. |
| Invalid policy осталась LKG | Проверить bounded lastError и received/effective revision; valid новый commit с revision выше прежних, затем protected targeted Bus Refresh. Старую revision не возвращать. |
| UNKNOWN202 после timeout change | Fault6000ms всё ещё включён; timeout1s не восстанавливает external API. `case2-fault-off`, затем проверка KNOWN отдельно. |
| Bus недоступен | Rabbit/Config Server health/targets, `case2-recovery` после восстановления. Running JVM держит LKG, cold required import может не стартовать. |
| Flag OFF/stale | Сверить reason/last successful sync/age на каждой JVM и DB health. Ошибка sync не продлевает freshness. Для ON использовать protected API, не прямой UPDATE без revision. |
| Case3 effect FAIL | Сохранить измерения. Проверить живой backlog обеих ON windows и frozen rate/pool/batch, CPU/connection acquire. Нужна отдельная корректная калибровка, не изменение thresholds внутри run. |
| Grafana No data | `make ports`; проверить Prometheus targets и реальный трафик нужного endpoint. Latency при нулевом traffic NaN, не0. История Prometheus emptyDir теряется при replacement. |
| UI forward исчез после rollout | Supervisors make ports переподключаются. Если lock stale, сначала проверить PID/command, удалить только мёртвый lock. Чужие listeners не убивать; PostgreSQL15432 независим. |
| Observer timeout120s | Начинать observer непосредственно до edit/PUT, не перед длинной GUI беседой. Сохранить failed evidence, проверить actual Git/runtime, reset и свежий RUN_ID. |
| IDE CUA timeout | Выполнить human review локально по CODE_MAP/runbook, записать конкретный feedback. CLI edit/E2E не заменяет GUI/public readability gate. |

`make reset RUN_ID=<fresh>` восстанавливает поддерживаемый prod baseline, сохраняет orders/PVC/artifacts/revisions. Он требует доступной shared infrastructure и не гарантирует disaster recovery. `make teardown CONFIRM=config-lab` удаляет dedicated cluster и его данные; для репетиции не нужен. Положительный destructive test NOT RUN. После ошибки читать конкретный artifacts/run-id, не старый PASS другого run.
