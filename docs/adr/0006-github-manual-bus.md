# ADR 0006 · GitHub и отдельный локальный Bus Refresh

Утверждено пользователем 2 декабря 2026. Заменяет ADR 0005.

GitOps source — https://github.com/Sheventon/production-config-gitops.git. Config source — https://github.com/Sheventon/production-config-properties.git. Оба репозитория публичные, чтение из Argo и Config Server не требует credentials. Fine-grained PAT с Contents read/write только этих repo хранится в `.lab/config-lab/credentials/github-token`, mode 600. Он используется host Git через askpass и не передаётся в Kubernetes.

В case2 Git push и применение разделены. `case2-change` меняет YAML, commit/push и проверяет прежнюю policy обеих JVM. `case2-refresh` вызывает стандартный `POST /actuator/busrefresh/production-config-demo:**` через loopback port-forward с bearer token. Bus AMQP/RabbitMQ доставляет адресный RefreshRemoteApplicationEvent двум независимым подпискам с уникальными Bus IDs. Клиенты заново получают данные Config Server. Используются прежние RefreshScope candidate, stable effective singleton, atomic immutable snapshot, validation, LKG и один snapshot на все попытки HTTP.

Config Monitor, `/monitor`, webhook extractor/validator, Gitea и входящий публичный transport удалены. Отсутствие webhook не является дефектом. Config Server разрешает только точный targeted POST локальному оператору с токеном. Другой target, отсутствие токена и сетевой доступ отклоняются. Forwarded headers не определяют адрес клиента. Broad refresh и busenv не используются.

Git push и Bus Refresh получают отдельные timestamps в `case2/events.ndjson` и отдельные native Grafana annotations. Ручной Git push отмечается `case2-mark`, задержка operator marker неизвестна и явно записывается. Измерение convergence начинается перед POST refresh. Ошибка annotations не подменяет runtime результат. Полная визуальная проверка Grafana остаётся частью этапа 08.

Факт доставки определяется общим event UUID в серверном и двух клиентских логах, фактическим received/effective SHA, HTTP duration/attempts и WireMock journal при прежних UID/JVM start/imageID. Ответ 204 сам по себе применение не доказывает. Повторный refresh той же policy сохраняет generation, snapshot и last apply time. Rollback имеет новую semantic revision и тот же явный refresh.

Основание механизма — [Bus endpoints](https://docs.spring.io/spring-cloud-bus/reference/spring-cloud-bus/bus-endpoints.html) и [адресация и уникальные IDs](https://docs.spring.io/spring-cloud-bus/reference/spring-cloud-bus/addressing.html). Runtime результаты и блокеры фиксируются отдельно в PROGRESS и artifacts.

Для обычного `git push origin main` bootstrap настраивает credential helper только в двух live clones. Helper `scripts/lib/github-credential.sh` читает PAT из защищённого host-файла и отвечает только GitHub HTTPS paths этих двух repo. Глобальная Git-конфигурация не меняется. Helper не запускают вручную в терминале, его stdout — закрытый credential protocol между Git и helper.

Опциональный `make case2-auto` заменяет ручной observer в одном подготовленном прогоне. Локальный процесс обнаруживает новый SHA в GitHub main, сверяет его с рабочим клоном и ответом Config Server, затем запускает существующие mark, targeted refresh и verify. Он использует тот же локальный защищённый маршрут. Время marker означает момент наблюдения нового SHA. Ручной маршрут и порядок core E2E сохраняются.
