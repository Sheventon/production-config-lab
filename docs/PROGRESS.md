# Ход работ v3.0 · 3 декабря 2026

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


## Local Simplification · 4 декабря 2026

PASS: патч применён к `7a1af99`, Python и JUnit/Testcontainers выполнены, Helm/Kustomize проверены, 26 выражений панелей прошли парсер Prometheus. В отдельном loopback Registry оба linux/arm64 образа опубликованы и доступны по digest после перезапуска. На существующем kind read-only проверка обнаружила пустой CRI registry path. Миграция проверена с парсером containerd из образа узла в отдельном контейнере с подменой restart/CRI.

NOT RUN по выбору пользователя: миграция действующего стенда, повторный bootstrap, pull из kind, demo 1–3, E2E, pause/resume и визуальная проверка Grafana с нагрузкой. Проверка состояния подтвердила три существующих Bound PVC и хранение прежней истории Prometheus в `emptyDir`.

## Этап10 · gate NOT RUN (проверки продолжаются)

Свежие81JUnit/10command tests PASS, repeat bootstrap/verify/infra/alert/security и p10-auto2 core PASS. Direct Git/curl1→2→3 runtime подтверждён с retry case3; полноценный повтор p10-repeat ещё выполняется. Native GUI IDE BLOCKED, human review ожидается. Исправлен доказанный stale port-forward defect в scripts/ports.sh, добавлен realTCP regression. Предыдущие failed/incomplete attempts сохранены; итоговую readiness до финальных проверок не заявляем. Текущая evidence — artifacts/v3-phase10/state.json. Watcher остаётся исключённым, empty-cluster/destructive проверки NOT RUN.

## Этап09 · реализация PASS, gate BLOCKED (2–3 декабря 2026)

Единые Makefile/load/manual/reset/e2e/teardown реализованы через существующие case helpers; Java/бизнес-код и versions не менялись. Core E2E p09-core2 PASS: последовательность1→2→3, тот же image, hot UID/JVM continuity, rollback/reset, реальные k6 и SQL. AC20/21/25/26/31 PASS. Watcher/extra commands не реализованы по повторному явному ответу пользователя.

Прямой Git/curl путь PASS (p09-direct-c1/c2, p09-fixed-c3): actual live clones, commit/push отдельно от Bus, protected PUT, before-action observers, markers с explicit uncertainty, T2/T3/T4. GUI IDE edit BLOCKED: macOS ScreenCaptureKit отказал доступу к редактору. Поэтому AC27 и общий stage09 gate BLOCKED, без ложного GUI PASS. Инструкции самостоятельного IDE пути в demo-runbook. Stage10 не начинался; core/full readiness NOT RUN.

Focused script tests, real negative commands и load-stop для всех3 cases прошли. Shared load lock/UID ownership, process deadlines, idempotent no-seed reset и recovery, current per-Pod traffic evidence существуют. Первый core p09-core остановился на reset owner guard; исправлен и повторён. Первая manual1 попытка получила честный bounded observer timeout во время недоступности GUI. Первая manual3 выявила shared URL file race observer/mark; исправлено PID suffix, regression test и реальный повтор PASS. Все failed artifacts сохранены. Reset сохраняет данные/артефакты и не уменьшает revisions.

Case3 auto p95 ON/OFF/ON34.16→18.53→33.57ms; direct curl retry67.58→14.96→41.30ms, RATE80 без changes pool4/batch1000/100ms. Реальные commits, no drops/errors, SQL drift0. Для retry добавлено bounded600k rows к сохранённому backlog первого failed run, данные не удалялись. Это local calibration, не production benchmark.

Repeat bootstrap завершил core monitoring/config/DB/Argo и baseline reset+33request smoke. Ports supervisors восстанавливают потерянный Service forward, чужой listener не завершается. Positive destructive teardown NOT RUN; exact CONFIRM/context guards проверены. [Итог](../artifacts/v3-phase09/verification.json), [команды и ограничения](../artifacts/v3-phase09/commands.md), [core evidence](../artifacts/p09-core2/core/verification.json). Финальные source checks и baseline см. verification.json.



## Этап 08 · PASS (2 декабря 2026)

Prometheus per-Pod + KSM + native Config Server/RabbitMQ metrics, Alertmanager и Grafana provisioned as code. Четыре core dashboards имеют 4 KPI/3 time-series и collapsed diagnostics, пятый явно INACTIVE. Все реальные PromQL/Grafana queries, KSM UID/image inventory и 1920×1080 screenshots проверены. AC-18/19/30 PASS по новой evidence. Реальный Rabbit stop_app/start_app дал firing/resolved в Alertmanager (received counters 0→1 для обоих статусов), Pod не менялся. Scoped annotation token разрешает только demo folder; org-wide annotations/admin POST403. Timeline сохраняется при API failure.

Config Server получил Prometheus registry через прежний BOM/strict locks; 10 unit filter tests PASS, build/startup/scrape PASS. Wrapper build PASS, cached unchanged app tests не выдаются за повторные integration tests. Monitoring повторно installed, Helm lint/template, server dry-run, promtool config/rules/tests и amtool PASS. Clean bootstrap на новом cluster NOT RUN. Текущий kind/data сохранены, business UID/start/imageID не менялись.

Sample k6: 8min,2 iterations/s, work+POST order+status, 2883 HTTP/checks,0 errors/drops; дополнительный 2min view-check отдельно сохранён. Config repo реально изменён/Bus refreshed/rollback для annotations, baseline28/4s/2; flag OFF/drain/ON baseline true revision15. Это не повтор stage06 contention benchmark. Исторические и финальные результаты не смешаны. Первые strict-lock/permission/legend errors исправлены и повторены, описаны в commands.md. Автоматический review отверг изменение условия per-Pod assertion; условие сохранено, исправлена ошибочная {{pod}} legend общего KPI.

[Сводка](../artifacts/v3-phase08/verification.json), [команды/ошибки](../artifacts/v3-phase08/commands.md), [dashboard API/queries](../artifacts/v3-phase08/monitoring/verification.json), [visual review](../artifacts/v3-phase08/monitoring/viewport-review.md). Core meetup ready и full deliverable ready остаются NOT RUN до применимых последующих проверок/репетиции. Stage07 не выполнялся; Watcher исключён, возвращён только inactive dashboard. Stage09/05R/06R не начинались.


## Текущий этап 06 · PASS

Реализованы flags/FeatureFlagService с обычными JPA Entity/Repository, protected GET/PUT, pessimistic row lock/@Version/DB clock и idempotent repeat. FeatureFlagCache — immutable snapshot, local poll 3s, monotonic age/stale 15s, unknown/uninitialized/stale OFF. Sync failure не меняет freshness. Два стандартных scheduler разделяют poll и batch/backlog; admission/in-flight синхронизированы с публикацией flag snapshot. ReportService выполняет bounded claim/SKIP LOCKED, UTC aggregate/upsert и mark в одной общей JPA/JDBC transaction. Processed metric обновляется после commit proxy. Shutdown запрещает новый admission. Existing migrations 002/003 сохранены с прежними checksum.

[Wrapper build/tests](../artifacts/v3-phase06/build-tests.log) PASS — 81 distinct JUnit checks. Реальные PostgreSQL проверки охватывают repeat/concurrent writes, commit failure 503, JSON/bounds/auth, old/concurrent cache revisions, monotonic age, cold/unknown/stale/recovery, отсутствие starvation, transactional rollback между aggregate/mark, concurrent no double count, SKIP LOCKED и lock timeout. [Повторные 9 checks](../artifacts/v3-phase06/final-integration.log) включают полный ContextRefresher и продолжение POST orders при недоступном flag read. Первые fixture/устаревшие phase02 assertions исправлены, failed logs сохранены.

Один новый business image развёрнут в существующем кластере через обычный GitHub commit/Argo. [Bootstrap](../artifacts/phase06-bootstrap/verification.json) PASS, 2 Ready/restartCount 0, actual DB/mock/per-Pod scrape. Code Map и http/case3-flags.http — реальный manual route. Startup calibration profile до измерения — Hikari 4, batch 1000, fixed delay 100ms при PostgreSQL limit 1 CPU; poll/stale 3/15s.

[Формальный case3](../artifacts/phase06-case3/case3/verification.json) PASS — RATE=80/DURATION=180s, 14 401 committed orders, 0 HTTP errors/dropped iterations, точный прирост DB rows совпал с k6. p95 27,10→3,21→47,79ms, PostgreSQL CPU 0,376→0,167→0,406 core. Report rows/s обеих JVM около 7k→0→7k. OFF T3=2,622s/T4=2,713s; после drain нет новых batches, backlog растёт, orders продолжают commit. Final count/sum reconciliation driftGroups=0, обработаны все 3 028 809 накопленных orders. UID/JVM start/imageID и status refresh generation не менялись. [Results/limitations](results.md).

Первый calibration run FAIL на ошибочной проверке backlog относительно pre-OFF точки, пока допустимые старые batches ещё завершались. Добавлен post-T4 SQL snapshot, формальный прогон повторён с теми же настройками. Исторические данные/evidence не удалялись. Source case2 comparisons обновлены для evolving flag/job diagnostics с сохранением проверки status policy/JVM/stable flag revision, regression PASS. Сравнение 05M прекращено по просьбе пользователя.

Manual curl PUT false/true и отдельный case3-verify MANUAL=1/rollback выполнены на localhost через тот же protected API. T0 manual marker не выдаётся за точный ack, actual curl receipts сохранены в phase06-manual. GUI IDE/Grafana visual review — NOT RUN. Core/full readiness остаются NOT RUN. Этапы 06R/07/08 не выполнялись. Следующая работа требует отдельного задания.



## Текущая миграция GitHub и ручной Bus Refresh

Изменение утверждено пользователем 2 декабря 2026, [ADR 0006](adr/0006-github-manual-bus.md). Gitea/Monitor/webhook исключены. Их упоминания в исторических отчётах ниже относятся к старым прогонам. Основной маршрут case2 теперь GitHub commit/push → отдельный защищённый локальный Bus Refresh → RabbitMQ → две JVM. Webhook не является блокером.

PASS — GitHub HTTPS Git из Argo внутри Docker/kind, push обоих разрешённых repo, live origins, Config Server GitHub source и Argo Synced/Healthy, 2 Ready, DB/status, k6 smoke и per-Pod scrape. [Bootstrap evidence](../artifacts/github-prod-bootstrap/verification.json).

PASS — JDK 25 wrapper build/test/integrationTest, 60 тестов, 0 failures/errors/skips. Удалены Monitor dependency/extractor и HMAC webhook code. Сохранены verifier/BOM/strict locks. Новый local/token/exact-target guard покрыт 10 JUnit checks. [Build](../artifacts/v3-github-manual-bus/build-tests.log).

Первый GitHub hot run применил policy на двух JVM за 9,419 с, push без refresh её не менял. Прогон FAIL на непересёкшихся in-flight probes — они завершились за 8,1 с до actual apply. Assertion сохранён, проверка переработана в пять bounded пар реальных HTTP запросов с per-Pod actual apply timestamp и journal. Отдельный rollback PASS за 9,164 с. Один Git retry понадобился после transient TLS error. Артефакты первого запуска сохранены в github-case2-e2e, окончательная повторная проверка PASS, см. ниже.

Повторный полный E2E PASS — [github-case2-fixed](../artifacts/github-case2-fixed/case2/verification.json). Изменение 8,126 с, rollback 8,022 с, invalid/LKG 9,169 с, valid recovery 12,523 с, pending refresh 6,896 с. Duplicate counter 0→1 на обеих JVM при прежних snapshot/generation/last apply. Cold start с required import завершился exit 1, работающие JVM сохранили LKG/liveness. 1201 request/300 с, rate 4, 0 HTTP failures/drops, 1076 KNOWN и 125 UNKNOWN. UNKNOWN p95 в сопоставимых окнах 8121,926→1010,505 мс, 65/28 samples. Actual in-flight overlap доказан на каждой JVM, journal подтверждает 2→1 attempts. Все UID/JVM start/imageID сохранились в hot interval. Final baseline revision 24.

Прямой edit/commit/push и отдельные Make mark/refresh/verify/rollback PASS в [github-case2-manual](../artifacts/github-case2-manual/case2/windows.json). Применение 8,343 с, rollback 8,062 с. 600 requests/150 с, 0 HTTP failures/drops. Baseline восстановлен с revision 26. Публичное открытие IDE/UI остаётся NOT RUN. Plain git push authorization дополнительно проверена в обоих live clones, scoped helper не меняет глобальный Git config.

Network Bus Refresh из Docker node вернул 403, без токена через loopback — 401, удалённый Monitor — 404. PAT отсутствует в Kubernetes Secrets. Gitea runtime удалён, все прежние PVC имеют те же UID. Flag остался true/revision 1/updated_at 2026-12-01 22:32:58.460368+00. JGit cache path исправлен без изменения прав пользователя контейнера.

Первый GitHub case1 rollout/rollback PASS за 104,181/57,673 с с прежним imageID. Во время initial startup один новый Pod дважды перезапустился с ConfigClientFailFastException / Read timed out. Проверка не скрыта. Для GitHub source startup ConfigMap получил SPRING_CLOUD_CONFIG_REQUEST_READ_TIMEOUT=15000, стандартный env priority над client YAML fallback 5000. Downstream status timeout/attempts не меняются. Повторная проверка после startup fix PASS — [GitHub case1](../artifacts/github-case1-fixed/case1/load-results.json). Rollout 54,049 с, rollback 59,094 с. Обе пары новых контейнеров имеют restartCount 0, actual heap 259522560→518979584→259522560 bytes, limits 512Mi→1Gi→512Mi и один прежний imageID. 1921 request/240 с при rate 8, 0 HTTP/network errors/drops, p95 103,926 мс. Это измерение локального low-load профиля, не гарантия zero downtime. Startup env→ConfigClientProperties binding отдельно доказан JUnit. Финальная совокупность — 61 passing JUnit check.

Финальная [сводка](../artifacts/v3-github-manual-bus/verification.json) и [точные команды/результаты](../artifacts/v3-github-manual-bus/commands.md). Повторный bootstrap/verify PASS в github-prod-repeat, 33 smoke requests, тот же финальный Pod set/imageID. Baseline — heap 256m/limit 512Mi, policy revision 26/4s/2, healthy mock, обе JVM Ready с нулём рестартов. Localhost ports Argo 18443, Prometheus 19090, app 18080, Config Server 18888 переподключены и readiness UP. Root .git отсутствует, diff проверяется по task snapshot через git diff --no-index --check. Source/evidence/Git histories scan не нашёл известных credentials.

Grafana native annotation publisher различает git_push/bus_refresh и хранит events.ndjson. Реальные Grafana API/panels/render пока NOT RUN, provisioned Grafana относится к этапу 08. Core/full readiness остаются NOT RUN, stage06 не выполнялся.

Этап 00 согласован для кейсов 1–3. Watcher исключён пользователем. Этап 01 разрешён отдельным заданием. Источники — AGENTS.md, [ТЗ v3.0](SPECIFICATION.md) и [русское руководство v3.0](CODEX_PROMPTS_RU.md). Подготовлены [архитектура](ARCHITECTURE.md), [план по этапам](IMPLEMENTATION_PLAN.md), [32 критерия](ACCEPTANCE_CRITERIA.md) и [карта показа PLANNED](CODE_MAP.md).

| Готовность | Статус | Что нужно для подтверждения |
|---|---|---|
| Core meetup ready | NOT RUN | Три последовательных live cases, ручной и автоматический маршруты, rollback/reset, фактическая читаемость исходников и Grafana, все core AC |
| Full deliverable ready | NOT RUN | Все 31 применимые AC трёх кейсов |

## Что проверено в этапе 00

- Прочитаны AGENTS.md и 581 строка SPECIFICATION.md, сверены этап 00 и таблица этапов руководства v3.0, проведена инвентаризация исходников, manifests, lockfiles, старых артефактов и рабочих clones. Артефакты phase03/04/05 остаются историей предыдущей схемы; новые evidence paths перечислены в матрице.
- macOS 26.6.2 arm64, Git 2.54.0, Java в PATH от Homebrew 27, Temurin 25.0.4.1+1 доступен в Gradle JDK cache. Docker CLI/Engine 29.8.2, Engine сообщает 14 CPU и 16 787 152 896 байт памяти. kubectl 1.37.0, встроенный Kustomize 5.8.1. Бинарники kind v0.33.0 и Helm v3.20.2 лежат в .lab/phase-03/bin. Фактический запас для surge под нагрузкой предстоит измерить.
- У kubectl по умолчанию context не задан. Явный .lab/config-lab/kubeconfig указывает на kind-config-lab. Read-only запрос в demo вернул production-config-demo, desired 2, ready 2. Это снимок существующей установки. Профиль v3, работоспособность кейсов и image continuity будут проверяться на отдельных этапах.
- Существуют Git-копии .lab/config-lab/repos/gitops-demo и config-demo, в корне исходного дерева отсутствует .git. Проверка изменений документов возможна через git diff --no-index по снимку до правок. Инициализация репозитория для этапа 00 не требуется.
- Платёжные endpoints/mappings/changelog, старые smoke и отсутствие orders/jobs/flag API требуют миграции. На этапе 00 переработаны документы и README, удалены замещённые ТЗ/промпты v2 и ADR о платёжном резервировании. Бизнес-код и стенд относятся к последующим этапам.

## Решения для согласования и проверки

| Вопрос | Предложение и способ разрешить |
|---|---|
| Как сохранить существующую БД? | Новые changeset для v3, проверить миграцию заполненной lab DB и чистый старт. Старые данные сохранить. Для нового order amountMinor предлагается трактовка «сумма всего заказа». |
| Что происходит при частичном отказе? | Status budget 12 с, fail-closed при cold start с invalid policy, LKG при refresh. Flag poll 3 с/stale >15 с, начальный batch 200 с fixed delay 500 мс. Это исходные параметры, проверить границы и contention на 05/06. |
| Что может заблокировать этап? | 01 — resolution GA/платформы и новый classpath с verifier. 03 — стабильный origin и согласование live Git с seed. 05 — подпись, порядок событий, обе доставки и actual Feign timeout. 06 — SQL concurrency, poll под нагрузкой и измеримый эффект. 08/10 — реальные series, визуальная и ручная проверка. |
| Есть ли конфликт в объёме? | Этап 03 допускает временный baseline, итоговый bootstrap по §10 требует Config Server/Bus, jobs и monitoring. Принимать AC-02 после интеграции, Один активный Deployment допускает временный третий Pod при rolling surge. |

Сверка документов охватывает идентификаторы AC-01..32, порядок всех 15 этапов, относительные ссылки, существующие файлы и seed, помеченные в CODE_MAP. Число файлов в четырёх маршрутах — 5, 7, 5 и 6. Исходные AGENTS.md, SPECIFICATION.md и CODEX_PROMPTS_RU.md сверяются побайтово со снимком перед правками.

На завершение этапа 00 обязательные runtime-проверки имели статус NOT RUN. Результат этапа 01 приведён ниже.

## Этап 01 · PASS

Проверены Wrapper/distribution по официальным checksum, JDK 25, GA POM и strict dependency resolution. Сборка дала два исполняемых приложения, один business JAR. Пустой admin-server исключён из graph. Добавлен ApplicationSmokeTest с @DisplayName и временной PostgreSQL. 13 прежних unit/context-тестов и один новый smoke прошли без failures/errors/skips.

Собранный JAR запущен отдельно на хосте. Два image собраны из одного JAR и проверены на linux/arm64 и linux/amd64 (второй через эмуляцию). В каждом запуске пять operational endpoints вернули HTTP 200, probes UP, присутствуют JVM metrics, включён verifier и выполнен graceful shutdown. Local-профиль использует тестовую БД. Предыдущий бизнес-код требует миграции на этапе 02.

[Версии и источники](versions.md), [команды](../artifacts/v3-phase01/commands.sh), [результат](../artifacts/v3-phase01/verification.json). Полные AC-01/23 остаются NOT RUN, поскольку включают проверки Kubernetes/E2E следующих этапов. Следующий разрешаемый этап — 02.

## Этап 02 · PASS

Добавлены feature package orders с DTO records/JPA, category BOOKS/ELECTRONICS/HOME, bounded amountMinor и quantity. POST возвращает CREATED после commit. Счётчик demo_orders_committed_total увеличивается afterCommit, timer включает завершение транзакции. Контрольная ошибка deferred constraint вернула 503 и сохранила прежний committed count.

Liquibase создаёт orders, sales_summary, feature_flags, pending индекс и flag true/revision 1. Clean schema не создаёт legacy payments. Upgrade-тест создаёт прежнюю схему, добавляет контрольную строку, применяет v3 и повторяет migration. Данные и checksum прежнего changeset сохраняются.

Workload выполняет CPU/CRC на одном буфере 1 MiB, до 500 мс и 16 одновременных операций. Status вызывает только GET /provider/status/{id} через общий Feign HC5, захватывает один snapshot на всю операцию. WireMock baseline 50 мс/fault 6000 мс. Контрольный fault дал 202 UNKNOWN, два GET, 8115 мс на стороне HTTP-клиента при baseline read timeout 4 с/2 attempts. Report baseline — 500 явно синтетических строк. Добавлены строгий JSON, ограниченные ошибки и Spring Security bearer для diagnostics. DEMO_OPERATOR_TOKEN обязателен при ручном запуске.

Финальная команда ./gradlew --no-daemon --console=plain clean test bootJar integrationTest — PASS: 45 тестов, 0 failures/errors/skips. Тесты проверяют actual HTTP, отдельное DB-соединение, journal, Runtime/MXBean, bounded inputs и метрики. Новый Spring Security 7.1.3 взят из Boot BOM, locks обновлены. Первый прогон обнаружил резервирование суффикса _created при экспорте метрики; имя исправлено вместе с контрактом и тестом. Отдельная неудачная компиляция EnumFeature сохранена в evidence, финальный прогон использует API Jackson 3.1.8.

[Проверенный результат](../artifacts/v3-phase02/verification.json), [команды](../artifacts/v3-phase02/commands.sh), [сборка](../artifacts/v3-phase02/build-tests.log), [scrape](../artifacts/v3-phase02/prometheus.txt). Переработаны Java/mappings платежей и routing, исторический SQL сохранён для upgrade. Lab scripts обновляются на этапах 03–05/09. Две реплики, cluster, Bus delivery, flag API/polling и SQL batch в этом этапе — NOT RUN. Следующий этап требует отдельного задания.

Финальная проверка diff через git diff --no-index --check по снимку исходников — PASS (в корне отсутствует .git). Проверены реальные пути CODE_MAP, относительные ссылки, 32 строки AC, @DisplayName у тестов, один business JAR и read-only WireMock mappings. AGENTS.md, SPECIFICATION.md, CODEX_PROMPTS_RU.md и исторический 001-payments.sql сохранены побайтово. [Diff](../artifacts/v3-phase02/changes.diff).

## Этап 03 · PASS для temporary baseline

Использован существующий изолированный config-lab, два Ready узла Kubernetes 1.36.4. Docker ARM64 сообщает 14 CPU и 16 787 152 896 байт RAM. Bootstrap больше не устанавливает Config/Bus, создаёт operator Secret, загружает один business image, обновляет lab GitOps через commit/push и ждёт Argo. Активен временный профиль baseline. Heap 256 MiB и container limit 512Mi сохранены. Полный prod bootstrap — NOT RUN.

Два private Gitea repo доступны через .lab/repos с устойчивыми origin на localhost:13000. Argo читает main pull-only учёткой. Проверенный commit a99539deb9e3b5012c73e45604b4aa06294b7378. Во втором успешном bootstrap commit, два UID/JVM и imageID сохранились. Реплики Ready без рестартов. POST /api/orders на одной JVM и GET через другую подтверждают общий PostgreSQL. Business/Gitea используют разные DB/roles. Обе JVM сделали реальные status GET в WireMock. Базовый Prometheus имеет два UP target с точным ожидаемым набором Pod. k6 constant-arrival-rate 4/s за 8s завершил 32 и 33 запроса в двух smoke, без HTTP errors и dropped iterations; трафик наблюдался на каждой реплике.

Первый smoke обнаружил устаревшую проекцию ConfigMap WireMock. Перед reset mappings добавлено bounded ожидание совпадения смонтированного файла. Повторный bootstrap/verify прошёл. Проверены Helm lint/template, официальный checksum Argo chart, server dry-run Kustomize, promtool, context guard, отсутствие анонимного доступа к private repos и diagnostics, RBAC, ClusterIP-only Services и повторный make ports. 8 unit/context-тестов прошли.

[Результат](../artifacts/v3-phase03/verification.json), [первый успешный smoke](../artifacts/v3-phase03-recheck/verification.json), [повтор](../artifacts/v3-phase03-repeat/verification.json), [команды](../artifacts/v3-phase03/commands.sh). Чистый bootstrap на пустом кластере — NOT RUN. Имеющиеся Config Server/RabbitMQ сохранены, Grafana/KSM/Alertmanager ещё не установлены. Пустой cluster и полный prod проверяются в применимых последующих этапах; готовность всего стенда — NOT RUN.

Финальные статические проверки Bash, относительных ссылок, immutable исходных требований и git diff --no-index --check — PASS. В успешных прогонах actual Runtime.maxMemory() на обоих Pod равен 259522560 байт (247,5 MiB при JAVA_TOOL_OPTIONS=-Xmx256m), значения и JVM start совпали. [Оценка resources](../artifacts/v3-phase03/resource-budget.json) учитывает все captured container requests и одну surge-реплику: 2,525 CPU и около 2,52 GiB базовых requests при доступных Docker 14 CPU / 15,63 GiB. Это проверка sizing по requests; нагрузочный rollout относится к этапу 04.

## Этап 04 · PASS

Реальные automatic change и Git revert выполнены в live .lab/repos/gitops-demo. Image не пересобирался. Автоматический commit d8867ff205a5bd5b128cc7b201fb79a14891b9f6 изменил ровно JAVA_TOOL_OPTIONS и memory limit; revert 110f5ab0c570f25bbe4e21cb239863aa551d0d3d восстановил baseline. Сходимость от ack push 62,69 с и 55,24 с. Actual heap 259522560 → 518979584 → 259522560 байт, limit 512Mi → 1Gi → 512Mi. Оба UID новые в каждом переходе, JVM start новый, один прежний imageID на всех репликах.

Два independent low-load прогона RATE=8/s, 240s. Автоматический — 1920 HTTP, p95 103,88 мс, 0 HTTP/network errors и dropped iterations. Прямой Git-маршрут — edit/diff/commit/push в том же live clone и отдельный revert; change 7b771c6b597043951f7cdc5abe5c368c3fd59afd, rollback 95e5c428d08152fafd27f5fc9785e8961c913c74. Observer измерил 58,64/52,70 с от ручной метки после ack, её задержка неизвестна. P95 103,78 мс, errors/drops 0. Наблюдаемая доступность не опускалась ниже двух, max non-terminating Pod count 3. Старые startup ConfigMap удалены после rollout, действующие ссылки сохранены. В логах уходящих JVM подтверждены начало и завершение graceful shutdown.

Focused проверки — PASS: Kustomize hash/heap/limit, strict server dry-run, отклонение посторонних Deployment и ConfigMap изменений, readiness при длинном k6 журнале, negative load-result tests. Исправлен SIGPIPE из-за короткого чтения jq, первоначально ошибочно остановивший rollback до push. Отдельная ошибка оболочки возникла при правке load.sh во время активного чтения прежним процессом; финальный файл проходит bash -n, повторный load-wait завершён с exit 0. Первичные логи сохранены.

[Итог](../artifacts/v3-phase04/verification.json), [авто evidence](../artifacts/v3-phase04-auto/case1/load-results.json), [прямой Git evidence](../artifacts/v3-phase04-manual/case1/load-results.json), [команды](../artifacts/v3-phase04/commands.sh). Публичный IDE/Argo UI walkthrough и Grafana — NOT RUN. Временный baseline-профиль сохраняется до этапа 05. Измеренные нулевые ошибки относятся к двум данным low-load запускам.

## Этап 05 · PASS

Config Server с @EnableConfigServer, private Gitea backend/Monitor и RabbitMQ/Bus проверены в prod. Bootstrap теперь создаёт required prod wiring. Перед measured interval выполнен отдельный startup rollout, затем обе business JVM сохранили UID, JVM start и imageID через все hot changes/outage/recovery и отдельный direct Git run. Record — StatusPolicy, HTTP path — PaymentStatusService.lookup с одними Request.Options на все attempts.

Основной E2E начался с revision 10. Под настоящим WireMock fault 6000 мс оба начатых запроса завершились 202 UNKNOWN с двумя GET за 8114/8115 мс. Git revision 11 дошла через подписанный Gitea webhook/targeted Bus до обеих JVM за 4,62 с. Новые запросы вернули 202 UNKNOWN с одним GET за 1002 мс. Git rollback значений новой revision 12 — 3,50 с. Invalid revision 13 отклонена, snapshot/generation/apply time revision 12 сохранены; correction 14 принята за 5,74 с. Для пропущенного hook revision 15 сервер уже читал новый SHA, клиенты оставались на 14; отдельный targeted recovery применил 15 за 1,22 с. При Config Server outage liveness/HTTP работающих JVM сохранились, новый бизнес-JAR с required import завершился с ConfigClientFailFastException. Сервер восстановлен.

Нагрузка RATE=4/s, DURATION=300s, VUs 64/96. 1201 запрос, 1138 KNOWN, 63 UNKNOWN, 0 dropped iterations и HTTP/contract ошибок. При неизменном fault p95 до/после — 8134,28/1012,47 мс по 31/15 UNKNOWN sample, request start оценён из k6 duration/completion time. Whole-run p95 1004,12 мс приводится отдельно. In-flight снимки реальные. Отдельный прямой edit/commit/push/observer/verify и rollback до revision 17 прошёл под 90s нагрузкой. Его fault windows — p95 8123,53/1007,62 мс, marker lag неизвестен. Флаг PostgreSQL сохранил true/revision 1 и исходный updated_at.

54 unit/context/integration tests прошли. Проверены native Gitea broadcast limitation/HMAC, repo/branch/file guard, ContextRefresher event ordering, concurrent apply, duplicates/stale/reused revision, in-flight snapshot, stable Hikari/transport и настоящий Bus converter. На обеих JVM в lifecycle logs HikariPool-1 запущен один раз, повторных start/shutdown в hot interval нет.

Первый E2E — FAIL: глобальная REST JSON strictness отклонила timestamp штатного Bus event. Исправление ограничено timestamp Refresh/Ack event types, unknown REST fields по-прежнему дают 400. Второй найденный дефект — Gitea PATCH active очищал branch_filter. Helper теперь передаёт main/events явно; отдельные disable/enable и HTTP guards проверены, hook восстановлен. Исходные failed artifacts сохранены, успешная evidence имеет отдельные run-id.

[Итог](../artifacts/v3-phase05/verification.json), [полный E2E](../artifacts/v3-phase05-case2-fixed/case2/verification.json), [нагрузочные окна](../artifacts/v3-phase05-case2-fixed/case2/windows.json), [direct Git](../artifacts/v3-phase05-manual-fixed/case2/windows.json), [команды](../artifacts/v3-phase05/commands.sh). Публичный IDE/UI walkthrough — NOT RUN. Final bootstrap с jobs/flag sync/Grafana и общая meetup readiness — NOT RUN. Следующий этап выполняется отдельным заданием.

После startup rollout переподключены принадлежащие lab localhost port-forwards к новым prod Pods. Старый app forward возвращал Empty reply. Текущий API перепроверяется через localhost после пересоздания известного ports.sh процесса; бизнес-Pods при этом сохраняются. Автоматическое переподключение port-forward при будущих rollout относится к lifecycle команд этапа 09.
