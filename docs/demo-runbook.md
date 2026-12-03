# Live demo: три независимых изменения

Перед репетицией один раз `make release` (если новые образы или первая миграция), `make up`, затем **явно** `make reset`. Убедиться, что две реплики Ready, открываются Grafana и Argo CD, оба живых Git-клона чистые на `main`. Не запускать одновременно несколько демонстраций. Не выполнять release/up посреди кейса. Все команды из корня проекта.

## 1. GitOps

`make demo CASE=1`

После сообщения Ready открыть `.lab/repos/gitops-demo/overlays/prod/kustomization.yaml` и изменить `JAVA_TOOL_OPTIONS=-Xmx256m` на `-Xmx512m`; в `base/deployment.yaml` поменять memory limit `512Mi` на `1Gi`. Commit и обычный push в согласованный main. Argo CD сам синхронизирует ресурсы. Grafana: `/d/lab-gitops`, heap, limit, replicas, uptime и ошибки. Runner проверяет новый Git SHA, оба новых Pod, actual heap и прежний imageID. Не нужен ручной marker/verify. Моменты первого обнаружения не равны точному push ack.

## 2. Config Server + Cloud Bus

`make demo CASE=2`

Runner начинает k6, показывает здоровую фазу, включает WireMock delay 6000 ms и проверяет реальные timeout/retry. По приглашению изменить `.lab/repos/config-demo/production-config-demo-prod.yml`: увеличить текущую revision на 1, `read-timeout: 1s`, `max-attempts: 1`; остальные ключи оставить. Commit/push. Дождаться приглашения refresh: runner проверяет новый SHA Config Server и прежнюю эффективную политику обеих JVM. Выполнить POST из `http/case2-config.http` в IntelliJ (environment `config-lab`). Bus доставляет событие; обе JVM перечитывают и валидируют конфигурацию. Grafana `/d/lab-config`. Runner проверяет revision, время операции, реальные WireMock attempts, неизменность UID/JVM/image. UNKNOWN остаётся UNKNOWN; ускорение не является восстановлением провайдера. Fault удаляется при выходе, в том числе при нормальной обработке прерывания.

## 3. Operational Feature Toggles

`make demo CASE=3`

Runner временно приостанавливает jobs для bounded подготовки backlog (пополняет до цели `SEED_ROWS`, default 1500000, не добавляет всё число при каждом запуске), включает jobs и запускает k6. Дождаться ON baseline. По приглашению выполнить `PUT enabled=false` из `http/case3-flags.http`. Runner проверяет обе реплики и drain, измеряет OFF window. По следующему приглашению выполнить `PUT enabled=true`. Runner проверяет прогресс обеих JVM, измеряет ON-after и сверяет данные. Grafana `/d/lab-flags`. `demo-measurement.json` содержит фактический p95, нагрузку, backlog и DB/pool evidence; отсутствие измеримого эффекта отдельно отмечается, а не превращается в успех производительности. Это не полный E2E.

## Повтор и остановка

По окончании каждого кейса runner останавливает только принадлежащую ему k6 Job, сохраняет `artifacts/<run-id>/caseN/` и не откатывает Git скрыто. `make reset` — отдельное, явное восстановление baseline без удаления заказов/PVC; revision при откате монотонно растёт. Повторять изменённый кейс после reset. Для прерывания Ctrl+C; если остановка была аварийной, проверить живые Job, fault, состояние флага и lock, затем восстановить baseline. Таймауты ограничены, оператор должен выполнить действия по приглашению. При необходимости менять RATE/DURATION/SEED_ROWS/WINDOW_SECONDS только в допустимом диапазоне.

`make e2e` автоматически изменяет согласованные конфигурационные Git-репозитории и вызывает реальные API, затем откатывает baseline на успешном пути. При ошибке сохраняет evidence; не удалять данные и не продолжать слепо. `make down` сохраняет контейнеры/PVC/registry и останавливает доступ; `make up` возобновляет. `make test` — Python script tests и Gradle tests, включая Testcontainers. Весь аудит и визуальная проверка нужны на настоящем локальном кластере.
