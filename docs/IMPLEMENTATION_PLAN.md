# План реализации v3.0

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


Изменение GitHub/case2 от 2 декабря 2026 утверждено пользователем. Миграция03–05 завершена; этап06 реализован, monitoring этап08 проверен. Gitea, Config Monitor и webhook исключены. `case2-change` делает только Git commit/push, `case2-refresh` отдельно вызывает защищённый локальный стандартный Bus Refresh. Явные Git push / Bus Refresh annotations и actual Grafana panels проверены на этапе08; текущие повторные проверки относятся к этапу10. Этап06 подтверждён своей evidence, общая репетиция остаётся отдельной работой. Исторические отчёты не заменяют повторную GitHub runtime evidence.

Утверждённый план трёх кейсов по [руководству](CODEX_PROMPTS_RU.md). Каждый этап получает собственное разрешение. Перед закрытием — релевантные тесты, проверка diff, обновление карты, статусов и фактических путей evidence. Новые JUnit-тесты, включая параметризованные, получают @DisplayName с описанием поведения.

## Миграционный план по исходному состоянию этапа 00

| Область | Что найдено | Минимальное изменение и момент проверки |
|---|---|---|
| Сборка | Wrapper, checksums, catalog, lockfiles, demo-app/config-server, зарезервированный пустой модуль admin-server | 01 сверяет resolution, verifier и runnable images. Исключить необязательный admin-server из core graph при ревизии settings. |
| API и БД | payments/*, flags/RoutingController, 001-payments.sql, mappings создания платежей и клиент /provider/primary/status/… | 02 убрать endpoints/клиенты создания и routing, заменить smoke/tests на orders/status, привести WireMock GET к /provider/status/{id}. Старые тексты changeset с записанными checksum сохранить для upgrades. Чистой v3-схеме дать baseline orders/summary, проверить миграцию существующей lab DB без удаления данных. |
| Heap и refresh | Deployment, GitOps overlay, локальный Bus Refresh, snapshot + HC5 и скрипты кейсов 1/2 существуют | 03–05 переиспользовать эти механизмы. Guard по origin, Spring Security и тесты нового бизнес-контракта обязательны. Проверить ограниченную работу workload: сейчас часть durationMs тратится в sleep. |
| Флаг и job | Пакет flags относится к routing, report/ReportService выдаёт синтетические строки | 06 добавить boolean и локальный poll, самостоятельный job и транзакционный batch. |
| Рабочие Git-копии | Скрипты используют .lab/config-lab/repos/* и временные порты | 03 подготовить .lab/repos/* с устойчивым origin через make ports. Старые clones/данные сохранить, сверить remote и seed, при расхождении остановить bootstrap до безопасного согласования. |
| Мониторинг и показ | Базовый Prometheus, k6 и артефакты прежних кейсов. Полной v3-команды e2e, новой DB-работы и provisioned Grafana в дереве нет | 03–06 добавить реальные метрики/проверки вместе с механизмами. На 08–10 собрать единый показ, проверить человека за экраном и оба способа изменения. |

## Этапы и условия выхода

| Этап | Работа и наблюдаемый результат |
|---|---|
| 00 | Сверить источники, границы и 32 AC. Выход — согласование владельцем архитектуры, плана и открытых решений. |
| 01 | Проверить official GA/checksum, strict locks, exact BOM/JDK, контейнерные архитектуры. Сборка и запуск каркаса с включённым verifier, тест и smoke. |
| 02 | API, PostgreSQL + Liquibase + JPA, настоящий WireMock, bounded workload, security, исходные snapshots. Unit/context + Testcontainers: commit/read/404/validation, real delayed GET, счётчики и transaction rollback. |
| 03 | Изолированный kind, GitHub live clones, Argo, две Ready реплики, probes, базовый per-Pod scrape, k6 smoke, повторный bootstrap. Промежуточный bootstrap явно помечается до интеграции 05/06/08. |
| 04 | Ручной и автоматический Git diff одного назначения под k6, Argo sync/health, замена обоих Pod, фактический heap/imageID, shutdown и rollback. |
| 05 | Обязательный Config Data import, отдельный защищённый локальный Bus Refresh, Bus fan-out, valid/invalid, отложенный/duplicate refresh, cold-start outage, фактический HTTP и rollback. |
| 05R | Независимое read-only review refresh/order of events/Feign options, in-flight и LKG. Дефекты отдельным заданием с повторным тестом. |
| 06 | Один flag, PUT/poll/freshness, admission/drain, реальный SQL batch, тест конкуренции и rollback. Обе JVM, непрерывные committed orders, сопоставимые ON/OFF/ON и записанная калибровка. |
| 06R | Независимое read-only review транзакций, poll starvation, stale, гонки OFF/drain, shutdown, двойного учёта и измерения нагрузки. |
| 07 | Исключён решением пользователя от 2 декабря 2026. |
| 08 | Завершить core bootstrap. Validate promtool, per-Pod targets/KSM, firing/recovery Alertmanager, Grafana API и реальные панели на 1920×1080. |
| 09 | Согласовать команды §13, безопасный reset/teardown, observer/mark, bounded verify, exit codes, k6 summaries и сопоставление ручного действия с Git/API скрипта. |
| 10 | Реальный 30–40-минутный core walkthrough в порядке 1→2→3, rollback/reset и повтор. Обновить README, runbook, results, limitations и фактическую CODE_MAP. |
| 11 | Независимый аудит 32 AC по diff, исходникам, реальным артефактам и human review. Проверить все 31 применимый AC. |
| 12 | Исправить конкретные дефекты, повторить затронутые проверки и финальный E2E трёх кейсов. |

Точные команды, условия и ожидаемые файлы для каждого AC приведены в [матрице приёмки](ACCEPTANCE_CRITERIA.md).

## Выполнено на этапе 02

Реализованы orders JPA/transaction/DTO, read-only /provider/status/{id}, CPU workload, report baseline 500 и операторская защита диагностики. Удалены legacy payment/routing Java и mappings. SQL 001 сохранён для upgrade истории, на чистой схеме помечается MARK_RAN без создания payments. SchemaUpgradeTest проверяет прежнюю БД и идемпотентное повторение. Smoke, контрактные и негативные проверки используют настоящие PostgreSQL/WireMock. Jobs, polling и runtime flag API — этап 06.

## Выполнено на этапе 03

Bootstrap/preflight/verify/ports согласованы с orders и token security, добавлен baseline профиль, live clones перенесены в .lab/repos без удаления исторических данных, GitOps обновлён обычным commit/push. Два успешных smoke и повторный bootstrap подтверждены. Чистая установка на пустом кластере и финальный prod bootstrap остаются NOT RUN.

## Выполнено на этапе 04

Case1 работает с .lab/repos/gitops-demo, snapshot/observer защищён operator token, prepare/change/verify/rollback и k6 проверяются через реальные Git/Argo/Kubernetes. Общая observation.sh используется автоматическим и прямым Git-маршрутом. Исправлена ложная отрицательная readiness k6 из-за SIGPIPE при раннем завершении jq над длинным журналом. Введён общий lock для case1 actions над shared clone. Публичный IDE/UI walkthrough и Grafana проверяются на последующих этапах.

## Реализация этапа 05

Обновлены Config Server, защищённый локальный targeted Bus Refresh, required prod Client/Bus и bootstrap. Переименованы record в StatusPolicy, сервис в PaymentStatusService. Case2 работает с .lab/repos/config-demo, общий flow используется automation и direct Git observer. Проверки охватывают локальный target/token guard, реальные события, concurrency/order/duplicates/LKG, Bus JSON timestamp и сохранение Hikari/transport identity. Runtime flag/jobs остаются этапом 06.

## GitHub migration — выполненная проверка

Два GitHub источника и scoped host credentials подключены, Gitea/Monitor код и chart удалены с сохранением PVC/DB. Раздельные case2-change/refresh и manual Git marker проверены на двух JVM. GitOps heap rollout/rollback повторены после обоснованного startup Config Client timeout 15000 мс через ConfigMap. Binding доказан тестом, business image не менялся в измеряемых кейсах. Wrapper checks 61, полный Bus E2E, manual route, k6, повторный bootstrap/verify PASS. Фактические пути в PROGRESS/AC и artifacts/v3-github-manual-bus. Real Grafana visual acceptance и четыре provisioned dashboards остаются этапом 08, с отдельными queries/цветами Git push и Bus Refresh. Следующий этап требует отдельного задания.

## Этап 06 · результат

Scoped implementation и tests/E2E выполнены, AC-13..16 подтверждены. Real FeatureFlagService/cache + два стандартных scheduler, ReportService atomic SQL batch, case3 scripts/k6/manual HTTP file и метрики существуют. Никаких SDK/feature service Deployment/Watcher изменений. Исторические schema migrations использованы без изменения checksum. Подтверждён измеренный эффект ON/OFF/ON на фиксированном calibration profile, ограничения в results.md. Independent 06R, dashboards/alerts 08 и full rehearsal 09–10 остаются отдельными заданиями. Не переходить автоматически.

## Этап 08 · реализация

Prometheus config/rules в lab-core/files; отдельный lab-monitoring chart — Grafana/KSM/Alertmanager, без Operator/CRD и Admin Server. Bootstrap автоматически вызывает install_monitoring и создаёт datasource/folder/dashboards/host annotation credential. make monitoring-install повторяет только monitoring upgrade, make monitoring-verify RUN_ID=... исполняет PromQL и Grafana datasource API. scripts/monitoring/capture.sh сохраняет обе JVM/inventory; alert-cycle.sh делает bounded stop_app/start_app RabbitMQ с recovery trap. CASE2 Git push/Bus Refresh и flag actions сохраняют отдельные реальные annotations. Только информационный extra dashboard возвращён последним заданием; этап 07 не выполняется.

## Этап09 · операторские команды (2–3 декабря 2026)

Реализация делегирует существующим helpers, бизнес-код не изменён. Makefile/public load/manual/reset/e2e/guarded teardown, shared load admission/UID ownership, seconds/minutes budgets и saved load reports существуют. Core E2E p09-core2 реально выполнил три cases/reset без install/rebuild. Прямой Git/curl маршрут и observer/mark выполнены; GUI IDE review BLOCKED из-за отказа macOS ScreenCaptureKit. Вне этого ограничения script/runtime evidence подтверждена, AC27 не объявляется PASS.

В ходе проверки найдены и исправлены reset owner mismatch и collision URL files между observer/mark; добавлены regression tests и PID-scoped files. Reset/rollback больше не seed, case3 seed остаётся явной подготовкой. Repeat bootstrap завершает все core компоненты, baseline reset и smoke. Watcher/extra commands исключены повторным решением пользователя. Stage10 не выполняется автоматически.
