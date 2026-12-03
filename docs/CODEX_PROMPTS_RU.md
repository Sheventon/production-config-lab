# План реализации и готовые промпты для Codex — Production Configuration Lab v3.0

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


**Уточнение этапа 09.** Пользователь повторно подтвердил: Watcher не выполнять. Командный контракт/E2E/нагрузки относятся только к кейсам1–3; watcher-enable/case4/e2e-extra не поставляются. Пятый inactive dashboard этапа08 остаётся информационным.

**Уточнение этапа 08 от 2 декабря 2026.** По последнему заданию поставляются четыре core dashboards и пятый информационный `lab-watcher`, явно INACTIVE/No data в prod. Это возвращает только dashboard, без Watcher, overlay, stage 07 или extra E2E; AC-17 остаётся исключённым (NOT RUN).


**Утверждённое изменение объёма от 2 декабря 2026.** Пользователь согласовал кейсы 1–3 и исключил кейс 4. Watcher, watcher-only overlay, Kubernetes Config starter, пятый dashboard, extra scripts и extra-проверки исключены из поставки. Этап 07 пропускается. AC-17 сохраняет номер для трассировки и исключён из приёмки решением пользователя, его статус NOT RUN. Для AC-18/20/21/23/25/28 применяется объём трёх кейсов. Полная поставка и готовность к митапу оцениваются по 31 применимому AC. Это изменение имеет приоритет над сохранившимися упоминаниями extra в исходном тексте.

Этот файл используется только с `AGENTS.md` и `docs/SPECIFICATION.md` **версии 3.0**. Он декомпозирует ТЗ, не заменяет и не ослабляет его. Старые промпты v2.0 с Unleash/маршрутизацией платежей больше не применять. Три основных live cases + отдельно проверяемый дополнительный Watcher. 32 критерия приёмки.

## 1. Как работать с промптами

1. Помести `AGENTS.md` в корень репозитория, `SPECIFICATION.md` и этот файл в `docs/`. Не включай теоретический конспект и речь в обязательный контекст реализации.
2. Используй один основной thread; вручную выбирай модель/reasoning перед каждым turn. Отправляй только один этап. Нельзя полагаться на текст промпта для смены модели. Рекомендации ниже используют уже обсуждавшиеся GPT-6.2 Sol/Astra и уровни Medium/High/Extra High; если в твоём интерфейсе названия отличаются или модель недоступна, выбери доступную сопоставимую модель. Эти рекомендации не являются результатами benchmark проекта.
3. Начни с этапа 00: архитектурный анализ, проверяемый план, без реализации. Утверди решения. Затем последовательно отправляй промпты. Перед новым этапом проверь diff, evidence и статусы AC. Не считать BLOCKED/FAIL/NOT RUN успехом. Если частичный этап не блокирует последующие, его перенос требует явного согласования.
4. На каждом этапе Codex добавляет реальные метрики, тесты и при необходимости небольшие case scripts. Не откладывать всё до интеграции мониторинга. Core case должен быть проверяемым с момента реализации. Автоматизация не скрывает механизм: используем те же live YAML/Git/API, которые будут открыты на митапе.
5. Код review: сначала критичные места на 05R (refresh), затем 06R (фоновая работа), в конце независимый аудит 11 в новом thread на том же рабочем дереве/коммите. Ревью без редактирования; исправления отдельным scoped prompt. Если нужно, используй Astra только для конкретного сложного дефекта. Sol Medium → Sol High → Astra High; Extra High для финального аудита. Не использовать Max по умолчанию.
6. Коммиты исходного репозитория делать самостоятельно после review либо явно авторизовать Codex. Обычные commit/push в два указанных GitHub lab repo входят в разрешённый scope. Не удалять данные или менять внешние ресурсы без согласования. При compaction используй промпт восстановления ниже.

Если начали проект по v2.0, не удаляй или переписывай существующий код вслепую. Сначала используй отдельный промпт миграционного анализа в конце файла, согласуй минимальный план переноса, затем выполняй актуальные этапы с учётом уже подтверждённых AC.

## 2. Этапы и модели

| Этап | Задача | Модель GPT-6.2 | Reasoning | Основные AC / gate |
|---|---|---|---|---|
| 00 | Анализ ТЗ, архитектура, план и AC | Astra | High | Карта AC-01..32, без PASS |
| 01 | Версии, Gradle и runnable skeleton | Sol | Medium | 01, 23 (частично) |
| 02 | Единое приложение, orders DB, status API, WireMock | Sol | High | 04, 08, 14, 23 (частично) |
| 03 | kind, bootstrap, GitHub, Argo, baseline | Sol | High | 02–04, 24 (частично) |
| 04 | GitOps + Rolling Update | Sol | Medium | 05–07, 27, 28 (частично) |
| 05 | Config Server + Bus, реальный refresh | Sol | High | 08–12, 27, 28 (частично) |
| 05R | Read-only ревью refresh/HTTP concurrency | Astra | High | 09–12, 29 (review) |
| 06 | Feature Toggles + реальная фоновая агрегация | Sol | High | 13–16, 27, 28 (частично) |
| 06R | Read-only ревью flags/jobs/transactions | Astra | High | 13–16, 29 (review) |
| 07 | Extra watcher-only mode | Sol | High | 17, extra parts of 20/21/23/25/28 |
| 08 | Monitoring, Grafana presentation views | Sol | High | 18–19, 30 |
| 09 | k6, commands, manual route, evidence/reset | Sol | High | 06, 10, 16, 20–21, 25–27, 31 |
| 10 | Core rehearsal, extra test, docs и CODE_MAP | Sol | High | 01–32, особенно 22–32 |
| 11 | Независимый финальный аудит (fresh thread) | Astra | Extra High | Аудит 01–32 |
| 12 | Исправления и повторная проверка | Sol | High | Фактический итог 01–32 |

Это 15 этапов, включая два промежуточных review. AC часто cross-cutting: частичный gate не доказывает полную приёмку. Этап 07 допускается перенести после core integration с разрешения пользователя; extra не должен блокировать core. При большом объёме этап можно делить на scoped turns (с тем же effort и сохранением gate), но не менять scope.

## Этап 00 — Архитектура, план, проверяемая декомпозиция

**GPT-6.2 Astra / High. Только анализ, без реализации.**

```text
Полностью прочитай AGENTS.md и docs/SPECIFICATION.md v3.0. Изучи текущее рабочее дерево и окружение. Выполни только этап 00 из docs/CODEX_PROMPTS_RU.md. Не пиши бизнес-код, не устанавливай инфраструктуру и не переходи к этапу 01.

Спроектируй самое простое решение, удовлетворяющее ТЗ: один business JAR/image, один активный Deployment из двух реплик, три core cases в prod и отдельно проверяемый watcher-only. Убери из предлагаемой архитектуры Unleash, создание платежей, payment routing и ненужные enterprise-компоненты. Оставь read-only status API, синтетические orders, реальную фоновую агрегацию PostgreSQL и один boolean toggle. Не вводи самостоятельный feature flag server/SDK.

Определи API/package/module boundaries, actual configuration ownership/precedence, стандартные читаемые Argo/Kustomize/Spring YAML, bootstrap order, безопасный refresh snapshot/Feign options, минимальную транзакционную batch обработку (claim/aggregate/mark), flag cache/poll/freshness/stale behavior, мониторинг и нагрузочный профиль, manual vs automated demo path и extra isolation. Найди противоречия, version risks и технические блокеры. Отдели подтверждённые официальной документацией факты от предположений, которые требуется проверить реальным запуском. Не заявляй непроверенную совместимость.

Создай docs/ARCHITECTURE.md, docs/IMPLEMENTATION_PLAN.md, docs/ACCEPTANCE_CRITERIA.md, docs/PROGRESS.md и только необходимые ADR. Подготовь начальный docs/CODE_MAP.md со статусом PLANNED: будущие ключевые файлы по кейсам, точные live paths, понятный маршрут Junior. Не выдавай проектируемые файлы за созданные. Сопоставь каждый AC-01..AC-32 с этапом, concrete check и evidence path; mark NOT RUN для непроверенных. Отдельно core readiness и full deliverable.

Предоставь краткий архитектурный отчёт на русском: решения, риски, вопросы, предполагаемые 3–7 файлов для показа каждого кейса. Остановись для моего согласования архитектуры. Не меняй ТЗ самостоятельно.
```

**Gate:** утверждены архитектура/план, все 32 AC отражены; нет ложных PASS; неопределённые версии и решения явно перечислены. Если есть возражения — отдельный запрос на исправление архитектуры.

## Этап 01 — Версии, Gradle и работающий каркас

**GPT-6.2 Sol / Medium.**

```text
Реализуй только утверждённый этап 01. Прочитай AGENTS.md, architecture, plan, progress, AC и разделы ТЗ 1–4, 10, 14–15. Проверь реальные GA artifacts, JDK 25, Gradle Wrapper/checksum, BOM, зависимые модули, образ/архитектуру (ARM64/AMD64 при доступности). Запиши проверенную матрицу и источники в docs/versions.md. Не отключай compatibility verifier; изменения версии за пределами согласованной patch policy обоснуй и согласуй.

Создай Gradle multi-module основу только для реальных приложений, version catalog/locking и один runnable business module. Добавь Spring MVC, validation, Actuator, test setup, простой local profile и минимальные health/metrics smoke tests. Подготовь читаемый Dockerfile с exec-form ENTRYPOINT и pinned base image. Config Server — отдельный infra module, без дополнительного бизнес-JAR. Не реализуй бизнес-кейсы/кластер сейчас.

Докажи actual dependency resolution, wrapper build/test и startup smoke; если доступен Docker, собери и проверь business image. Обнови progress/AC evidence, сверяй код с AGENTS.md, git diff --check. Приведи точные команды, результаты, блокеры. Остановись.
```

**Gate:** реально собранный и запущенный skeleton, pinned version matrix; не двигаться с несовместимым стеком. Docker blocker явно обозначить.

## Этап 02 — Единое приложение, API и реальные PostgreSQL/WireMock

**GPT-6.2 Sol / High. При необходимости разделить 02A (API/work/status/report) и 02B (orders/DB), не меняя gate.**

```text
Реализуй только этап 02. Изучи разделы ТЗ 3–5, 7.2–7.3, 8, 14–15 и существующий код. Создай понятные feature packages, DTO records, validation, error contract. Реализуй bounded workload endpoint, read-only status endpoint с baseline policy, POST/GET синтетических orders с реальной PostgreSQL и report endpoint (baseline 500). Добавь actual per-Pod diagnostics, health и базовые Micrometer metrics. Не создавай платежи, provider routing, Unleash или отдельные сервисы.

Создай Liquibase migrations orders, sales_summary и feature_flags, baseline flag seed и индекс для pending orders согласно ТЗ. Для обычных CRUD используй JPA; transaction/concurrency details batch и runtime flag будут на этапе 06. Заказы возвращают CREATED только после commit. Сохрани простую доменную модель. Не симулируй будущую flag/refresh интеграцию и не сообщай её успех до этапов 05/06. Реализуй реальный read-only WireMock status API и fault mappings с 6000ms delay. Установи baseline actual HTTP timeout/retry и 202 UNKNOWN semantics. Предусмотри immutable policy per operation; конкретная refresh доставка на этапе 05.

Добавь тесты REST contracts, bounds, order persistence/commit с Testcontainers PostgreSQL, Liquibase, actual HTTP timeout/attempt count и UNKNOWN без side effects. Проверь метрики и error handling, bounded workload/report limit. Запусти wrapper build, unit/context/integration checks. Обнови CODE_MAP с реальными файлами, AC/progress, evidence. Не переходи к cluster/Bus/flags. Остановись.
```

**Gate:** локальные endpoints работают с настоящими PostgreSQL/WireMock, синтетический заказ реально сохранён, status timeout доказан HTTP тестом. Базовые метрики и карта кода актуальны. Фоновые jobs/flag sync ещё NOT RUN.

## Этап 03 — Воспроизводимая core инфраструктура

**GPT-6.2 Sol / High.**

```text
Реализуй только этап 03. Изучи ТЗ 2–5, 10–15. Создай isolated kind config-lab bootstrap/preflight, pinned charts/images, generated Secrets, PostgreSQL, WireMock, Argo CD. Создай два настоящих GitHub repo production-config-gitops/production-config-properties из repo-seeds и рабочие clones .lab/repos/...; зафиксируй их URL/пути. Argo реально читает GitOps repo. Не требуй Unleash/Watcher/Admin Server. Пока этапы Config Server/Bus/flags не завершены, baseline wiring может быть временным только с явной фиксацией; не считать final bootstrap завершённым.

Разверни один business image, один Deployment из двух реплик и Service. Настрой startup/readiness/liveness, graceful shutdown, identity через Downward API, resources, protected management/operator boundaries, реальные per-Pod metrics endpoints. Достаточный surge budget; не привязывай liveness к общим внешним системам. Kustomize/Argo YAML должны быть открываемыми и понятными. Проверь Helm/Kustomize output. Добавь маленький реальный k6 smoke и базовый Prometheus per-Pod scrape; не откладывай evidence до этапа 08.

Проверь 2 Ready, фактический order insert/read, WireMock status call, реальные remotes/clone/Argo connection, трафик через Service. Bootstrap/verify повторяемы для реализованных компонентов, ports только localhost. Документируй credentials retrieval, не логируй secrets. Запусти smoke и relevant checks; AC/progress/CODE_MAP обнови. Не выполняй heap change или runtime refresh в этом этапе. Остановись.
```

**Gate:** рабочий isolated cluster, две Ready JVM, actual DB/mock integration, remotes и smoke traffic, basic scrape. Не выдавать временную baseline архитектуру за final prod.

## Этап 04 — Case 1: GitOps + Rolling Update

**GPT-6.2 Sol / Medium. High только при сложной диагностике reconciliation.**

```text
Реализуй только этап 04. Прочитай ТЗ 3.1–4, 6, 10–15. Реализуй startup ConfigMap через Kustomize configMapGenerator/hash, readable Deployment и Argo Application. В реальном gitops-demo repo изменение JAVA_TOOL_OPTIONS -Xmx256m → -Xmx512m и memory limit 512Mi → 1Gi должно автоматически менять Pod template и запускать rollout через Argo CD. Не rebuild image, не kubectl apply/rollout restart вместо GitOps. Безопасный prune и surge проверяй.

Реализуй case1-prepare/change/verify/rollback и case1 k6. Manual path: открытие реального .lab/repos/gitops-demo, изменение actual YAML в IDE, git diff/commit/push, Argo UI, verify; автоматический change делает тот же diff. Укажи фактические пути и короткую цепочку файлов в CODE_MAP. Сохраняй initial expected Pods, actual Runtime.maxMemory, memory limit, new UIDs, same imageID, JVM start times, Ready, Argo sync/health и errors/dropped iterations при непрерывной нагрузке. Покажи rollback Git commit и восстановление baseline; не обещай zero downtime без measurement.

Запусти manifest validations, focused tests и реальный lab case при доступности. Запиши AC-05..07, cross-cutting evidence (27/28 и др.) с реальными результатами. Обнови progress, проверь diff и остановись.
```

**Gate:** настоящий remote commit приводит к замене двух Pod, heap/limit изменены, imageID прежний; Git rollback проверен. Manual route и load evidence доступны, ошибки честно отражены.

## Этап 05 — Case 2: Spring Cloud Config + Bus

**GPT-6.2 Sol / High. Astra High для подтверждённого сложного refresh blocker.**

```text
Реализуй только этап 05. Прочитай ТЗ 3–5, 7, 10–15 и baseline status code. Создай маленький настоящий Config Server с @EnableConfigServer, GitHub Git backend, реальный RabbitMQ/Bus AMQP, Config Client с required import в prod. Уникальные Bus IDs и broadcast обоим экземплярам; readable server/client YAML. Git commit/push отдельно от защищённого локального POST /actuator/busrefresh/production-config-demo:** → стандартный Bus event → обе JVM fetch config. case2-change только commit/push, case2-refresh отдельно инициирует Bus. Gitea, Config Monitor, /monitor, webhook, Smee, tunnel, reverse proxy и Actions Runner исключены. busenv не использовать.

Реализуй читаемый StatusPolicy record, небольшой RefreshScope candidate, stable effective singleton + validated atomic Last Known Good snapshot. Проверь действительный порядок refresh events, concurrent apply, duplicate handling, validation и received vs effective diagnostics. Одна policy на всю операцию и retries. Применяй реальные Feign Request.Options per operation (либо доказуемый согласованный эквивалент), singleton transport, никаких скрытых retries. Не делай generic config framework, не refresh Hikari/scheduler/cache. Обнови bootstrap до required prod config.

Case2: WireMock healthy → 6000ms delay → реальный config repo diff 4s/2 → 1s/1, revision+1 → commit/push → проверить прежнюю policy → отдельный case2-refresh → RabbitMQ/Bus → обе effective JVM. Manual edit в IDE и case2-change используют один Git-механизм, после него отдельный case2-refresh. Grafana показывает Git push и Bus Refresh раздельно. Подтверди actual HTTP duration/attempts через mock journal, UNKNOWN отдельно от KNOWN, same UID/start/imageID. Под нагрузкой измеряй in-flight/p95, не обещай восстановление внешнего API. Проверь invalid candidate (LKG), recovery, rollback новым revision, отложенный и повторный targeted refresh, startup vs running при недоступном Config Server. Восстанови baseline. Не изменяй unrelated flags.

Добавь focused unit/context/integration/E2E tests и actual metrics. Обнови CODE_MAP: ConfigServer main, YAML, live config repo, candidate/effective snapshot и PaymentStatusService. Запиши AC-08..12 и cross-cutting evidence, команды/блокеры. Проверь diff, остановись.
```

**Gate:** реальный GitHub commit/push и отдельный защищённый локальный Bus Refresh; обе существующие JVM фактически изменили HTTP timeout/retry, не только Environment/gauge. Invalid LKG/rollback/recovery проверены, code path понятен.

## Этап 05R — Независимое промежуточное ревью refresh

**GPT-6.2 Astra / High. Read-only, желательно отдельный review thread на том же рабочем дереве.**

```text
Выполни только read-only review реализации через этап 05. Изучи AGENTS.md, разделы ТЗ 3–4, 7, 14–15, ADR, настоящие классы, тесты и evidence. Не редактируй source и не переходи к этапу 06.

Проверь event order RefreshScope, concurrent/duplicate refresh, snapshot immutability и capture once, invalid LKG, revision consistency, actual Feign options, retry semantics, UNKNOWN, unique Bus IDs/targeting, local Bus Refresh authorization, config startup/failure/recovery и правдивость metrics. Ищи конкретные реальные failure scenarios и missing regression tests. Оцени readability actual YAML и code path: можно ли объяснить их Junior без переходов через лишние слои? Не предлагай перепроектирование без доказанного дефекта.

Выдай замечания по severity с file:line, нарушенным AC, способом воспроизведения, минимальным исправлением и необходимой regression check. Раздели подтверждённые дефекты, риски и непроверенные предположения. Напиши, что реально проверил. Не выдумывай замечания ради полноты отчёта. Остановись.
```

**Gate:** критичные найденные дефекты исправляются отдельным remediation prompt в основном thread до 06; повторить affected checks. Ревью не считается выполнением AC без фактических тестов.

## Этап 06 — Case 3: Operational Feature Toggles + фоновые задачи

**GPT-6.2 Sol / High. При необходимости 06A (flag service), 06B (jobs + scenario), обе части обязательны.**

```text
Реализуй только этап 06 по ТЗ v3.0, разделы 3–5, 8, 10–15. Не использовать Unleash, SDK, feature service Deployment, targeting, payment routing. Один boolean report-generation-enabled в существующей PostgreSQL. Создай простой protected admin GET/PUT с atomic monotonic revision, idem повторным PUT, updatedAt, validation и error contract. Локальный immutable flag snapshot в каждой JVM, bounded poll примерно 3s, actual last successful sync timestamp/age, stale/uninitialized/unknown → effective OFF для некритичных jobs; при ошибке не обновлять freshness. Не обращаться в DB за флагом в каждом business request; не использовать Spring refresh для переключения.

Реализуй обычный @Scheduled ReportGenerationJob, который проверяет effective flag перед batch. Реальная ограниченная SQL агрегация orders → sales_summary с claim/aggregate/mark processed в одной транзакции (FOR UPDATE SKIP LOCKED или доказанный эквивалент), без дублирования между двумя репликами. Clear transaction boundary, rollback on failure, bounded timeouts and batches; уже начатая порция заканчивается, новые не стартуют после convergence/drain. Backlog остаётся; ON возобновляет bounded работу с теми же settings. Никаких универсальных scheduler/feature frameworks, дополнительных workers/deployments, fake contention или sleep в order path. Poll не должен голодать из-за job. Не перезапускай cache/scheduler при Config refresh.

Подготовь case3-prepare (seed bounded backlog, effective ON и actual progress), case3 k6 (реальные POST /api/orders), case3-disable/enable/verify/rollback. Manual path: показать FeatureFlagService, ReportGenerationJob, ReportService, migration и authorized PUT через IDE HTTP file/curl; автоматический скрипт вызывает тот же API. ON→OFF→ON под одинаковым offered rate: обе JVM effective OFF, T3 convergence и T4 drain, новых batches нет, backlog сохранён, committed orders продолжаются, UID/start/imageID unchanged, no Spring refresh. Измерь реальные batch rate/rows/in-flight, pool/DB contention, p95/успешность orders и cache age. Откалибруй bounded workload заранее (не менять settings во время сравнения); если contention/эффект не наблюдается, честно зафиксируй недостаточную наглядность и предложи корректную калибровку, не фальсифицируй результат.

Проверь flag repeat/concurrent writes, cold/stale/sync failure/recovery, транзакционный rollback и no double count на concurrent transactions, OFF/drain/backlog/ON, реальные order commits и cross-Pod behavior. Добавь unit/context/integration/E2E и metrics. Обнови CODE_MAP, AC-13..16 и связанные, evidence/progress. Проверь diff. Остановись.
```

**Gate:** флаг реально хранится в БД и применяется локально обеими JVM; SQL работа реально приостанавливается и восстанавливается без потери/double count, с реальными заказами. Измеренный эффект и ограничения задокументированы, кейс достаточно нагляден для репетиции.

## Этап 06R — Независимое ревью флагов и фоновой работы

**GPT-6.2 Astra / High. Read-only.**

```text
Выполни только read-only review case3 по actual code, spec 3–5, 8, 14–15, AGENTS.md, ADR, tests и evidence. Не редактируй код. Проверь atomic flag revision/PUT, freshness и monotonic cache update, fail-safe stale/cold startup, polling starvation/failure, operator auth, отсутствие DB lookup на каждый запрос, scheduler check boundaries, race при OFF, bounded in-flight/drain, transaction claim/aggregate/mark, cross-Pod duplicate/lost work, rollback и безопасный resume. Проверь counters после commit и достоверность backlog/active metrics. Убедись, что реальная конкуренция ресурсов измерена, offered rate сопоставим, нет искусственной latency или unbounded load. Оцени простоту code path и разумность каждого класса.

Верни severity-ordered findings с file:line, AC, concrete failure/reproduction, minimal fix и regression test; отдельно подтверждённые баги, риски и недостающие проверки. Не требуй enterprise payment semantics или отдельной flag платформы. Не выдумывай findings. Остановись.
```

**Gate:** review доказуемых проблем, устранение блокеров/high impact с отдельным remediation prompt до зависимых этапов. Не делать неподтверждённые рефакторинги.

## Этап 07 — Дополнительный Case 4: ConfigMap Hot Reload

**GPT-6.2 Sol / High. Не должен блокировать core bootstrap.**

```text
Реализуй только дополнительный этап 07 по ТЗ 1, 3–4, 9–15. Сделай установку Spring Cloud Kubernetes Configuration Watcher opt-in (make watcher-enable / WATCHER=1). Один business image и тот же Deployment; отдельный watcher-only overlay. Config Client/Bus отключены в этом режиме, отсутствие запросов к Config Server при startup/refresh проверить. Official Watcher, minimal scoped RBAC, labels/discovery и private HTTP refresh на обе реплики. Не использовать env/subPath для dynamic keys.

Mode switch rollout отдели от измерения hot reload. Stable-name runtime ConfigMap без hash/checksum trigger, report revision + max-page-size 500 → 100 через реальный GitOps commit; обе JVM возвращают actual 500/100 rows, effective revision меняется, UID/JVM start/imageID после подготовки прежние. Проверь invalid candidate/LKG и rollback с новой revision, reset to prod. Case4-prepare/change/verify/rollback, k6/evidence. Не использовать ручной refresh как доказательство Watcher flow. Не усложняй core cases и не требуй установки watcher при обычном bootstrap.

Обнови CODE_MAP extra, AC-17/extra evidence и progress. Отдельно укажи, что переключение overlay требует rollout, а само изменение ConfigMap — нет. Парный эксперимент со StatusPolicy только если отдельно согласован. Запусти relevant checks, проверь diff и остановись.
```

**Gate:** рабочий extra механизм, mode isolation, actual limit 500→100, no restart в измеряемом интервале, rollback/reset. Core readiness не зависит от установки extra; full deliverable требует его проверки.

## Этап 08 — Prometheus, Grafana и Alertmanager

**GPT-6.2 Sol / High.**

```text
Реализуй только этап 08. Прочитай ТЗ 11–12, 13.2, 14–15, проверь actual instrumentation в коде. Интегрируй Prometheus per-Pod scrape, kube-state-metrics, реальные инфраструктурные health metrics, Alertmanager. Grafana provisioning as code: datasource prometheus, stable UIDs и folder, 4 core dashboards (overview, gitops, config, flags/background jobs) + extra watcher dashboard. Никаких ручных импортов. Core dashboards работают без watcher; extra явно inactive/no data в prod. Spring Boot Admin только опционально.

Сделай presentation views: first viewport 1920x1080, 2–4 крупных KPI, 2–3 ключевых time-series, понятные units, readable legends per Pod, change annotations, детали в нижних/сворачиваемых rows. Используй отдельные panels/axes для разных единиц. Приведи actual metrics к контракту ТЗ; проверь /actuator/prometheus и Prometheus API, правильные histogram_quantile aggregations, actual heap/UID/start/revision, status UNKNOWN отдельно, real order commits, batch started/inflight/processed/backlog, flag effective/age и actual DB/pool contention. Не hardcode “2/2 updated”, no fake series, missing/stale ≠ 0/success. Для backlog не суммируй одинаковый global count по Pod. Сохрани definitions/PromQL в docs/metrics.md. Реализуй scoped annotations/timeline fallback.

Проверь dashboard JSON, API и реальные panels на sample traffic обеих JVM, визуальную читаемость на 1920x1080 (реальные скриншоты, если доступно; иначе отметь visual check BLOCKED до ручного review). Проверь promtool, реально вызови и восстанови хотя бы один meaningful alert. Не подменяй Grafana chart статической картинкой. Запиши AC-18/19/30 и evidence, обнови CODE_MAP links, progress. Проверь diff и остановись.
```

**Gate:** все core dashboards provisioned и запрашивают реальные samples, реальный alert fired/recovered, обе реплики scraped, presentation review с фактическими панелями. Extra dashboard проверяется в extra run.

## Этап 09 — k6, Makefile, ручной маршрут и evidence

**GPT-6.2 Sol / High.**

```text
Реализуй только этап 09. Прочитай ТЗ 11–15, существующие k6/Makefile/scripts. Собери единый интерфейс из уже работающих case helpers, не переписывай без причины. Реализуй полный контракт команд §13: preflight/bootstrap/verify/ports/load/load-stop, case1/2 prepare/change/verify/rollback, case2 fault/invalid/recovery, case3 prepare/disable/enable/verify ENABLED=/rollback, reset/e2e, guarded teardown и отдельные extra commands watcher-enable/case4/e2e-extra. Core e2e не устанавливает watcher или дополнительные charts. Все команды bounded/context-safe, idempotent где практично, nonzero on failed verification. Сохраняй data/evidence при reset, не меняй чужие кластеры. Bootstrap завершает настройку всех core компонентов.

Унифицируй 3 core k6 scripts + smoke и отдельный extra script: parameterized constant-arrival-rate, RUN_ID, adequate VUs/timeouts, offered/achieved RPS, dropped iterations, actual body/business checks, saved summaries. Verify both Pods receive traffic. Case3 ON/OFF/ON с тем же offered load/DB/pool/batch limits, реальными order commits/backlog/processed counters; не скрывать отсутствие contention. Case2 UNKNOWN отдельно от технических errors.

Ручной путь обязателен: exact commands для IDE edit live clones→git diff/commit/push cases1/2; authorized curl/.http PUT false/true case3. Автоматизация вызывает те же Git/API. Добавь простые observe/mark commands или эквивалент, чтобы перед manual action захватывать expected Pod set, после ack фиксировать T0 и annotation. Укажи observation uncertainty. Evidence: per-Pod UID/start/imageID/effective, T0/T1 if measurable/T2/T3, case3 T4 drain, before/after, real logs/k6, compare all expected replicas. Unexpected Pod replacement in no-restart scenario = failed/inconclusive. Не уменьши expected set молча. Reset восстанавливает prod/healthy mock/heap/policy/flag ON, не откатывая revision и не стирая evidence. Подготовка case3 seed bounded backlog отдельно.

Прогони focused normal and negative script tests, manual route на core cases, rollback/reset при доступности. Документируй команды, результаты/блокеры, AC-20/21/25/26/27/31 и cross-cutting statuses, update CODE_MAP/progress. Проверь diff, остановись.
```

**Gate:** real repeatable actions, manual route и auto path эквивалентны, safe reset, actual evidence, no fake timestamps или unbounded waits. Нагрузки и изменения доступны оператору без rebuild.

## Этап 10 — Полная репетиция и документация для докладчика

**GPT-6.2 Sol / High.**

```text
Выполни только этап 10. Полностью прочитай SPECIFICATION v3.0, AGENTS, architecture/plan/AC matrix. Из чистого dedicated lab setup, если авторизовано и доступно, выполни make preflight/bootstrap/verify, wrapper unit/context/integration tests, infra/dashboard checks и make e2e. Не уничтожай существующие данные/чужие кластеры. Затем проведи именно интерактивную core rehearsal: один prod stand, неизменный image, 3 кейса подряд, actual live YAML/code в IDE (при отсутствии GUI отметь manual/visual review как BLOCKED и предоставь точные инструкции пользователю), обычный Git commit/push cases1/2, реальный authorized PUT case3, continuous k6 и реальные Grafana panels. Между core кейсами не rebuild, не install charts, не switch profile. Case3 проверить ON/OFF/ON и backlog, calibrated real contention. Измерь actual outcomes, convergence, errors/dropped iterations. Rollback/reset и repeat run с новым RUN_ID. Отдельно выполнить make e2e-extra с watcher-only и возвратом в prod; не смешивать его mode switch с core rehearsal или hot reload interval.

Обнови README (quickstart, ресурсы/versions, URLs, creds, load/stop/reset/teardown), docs/demo-runbook.md (30–40 минут, preconditions, manual/auto actions, recovery и genuine fallback evidence), docs/CODE_MAP.md (actual 3–7 core files, symbols, live repo paths, dashboard links, no fake files), docs/metrics.md, docs/results.md (hardware, load profile, measurements), docs/limitations.md/troubleshooting.md. Проверь каждую ссылку Code Map против настоящего repository; не включай запланированные файлы как готовые. Проведи human readability walkthrough: понятные Java/YAML, no unnecessary indirection, правильные graphs at 1920x1080. Если требуется человеческая оценка/GUI, запроси конкретный review как незакрытый gate, не заявляй его выполненным.

Сопоставь все AC-01..32 с actual evidence, статусами PASS/FAIL/BLOCKED/NOT RUN. Различай core readiness и full deliverable readiness. Исправляй только bounded defects с ясной причиной, не меняй scope/thresholds без согласования, не выдумывай результаты. Верни реальный readiness report, exact verification commands, evidence paths и незакрытые проверки. Остановись перед этапом 11.
```

**Gate:** три core интерактивных кейса реально воспроизводятся в одном режиме, Grafana и actual code map готовы, repeat после reset подтверждён. Extra проверен отдельно или честно BLOCKED. Не выдавать E2E без GUI/user review за подтверждённую публичную читаемость.

## Этап 11 — Независимый финальный аудит

**GPT-6.2 Astra / Extra High. Новый thread, read-only.**

```text
Выступи независимым senior reviewer. Выполни только этап 11 на фактическом release candidate commit/working tree. Полностью прочитай AGENTS.md и SPECIFICATION.md v3.0, architecture, all AC-01..32, ADR, CODE_MAP, results/runbook и available evidence. Считай предыдущие PASS claims гипотезами до проверки. Не меняй код, не ослабляй требования.

Проверь весь проект: один business app/image/deployment, correct configuration ownership; Java/Spring readability, no overengineering, actual main code paths; actual GitOps manifests/live repo and rollout; actual local authorized Config Server/Bus Refresh, unique IDs, RefreshScope event order, validation/LKG, Feign per-operation options/UNKNOWN; real flag API/DB/cache freshness, scheduler, claim/aggregate/mark atomic transactions, concurrent two-Pod work, OFF/drain/resume/backlog; no Unleash/payment routing remnants in required flow; optional watcher isolation and same-image guarantees; Kubernetes probes/shutdown/security/RBAC/secrets; genuine per-Pod evidence, k6 validity including case3 real contention and same offered rate, PromQL/Grafana provisioning/visible central plots/annotations, alert, failure/recovery/reset. Проверь manual Git edit/PUT paths и отсутствие rebuild/profile switch between core cases, CODE_MAP actual file/symbol links. Убедись, что это работающий проект для митапа, а не только тестовые заглушки. Оцени тесты на false positives и missing negative/concurrency coverage. Выполни доступные безопасные проверки в isolated lab только в согласованных границах; укажи неисполненные.

Верни severity-ordered findings (blocker/high/medium/low), file:line или evidence path, AC, concrete failure, минимальное исправление и regression check. Отдельно confirmed defects, risks, missing evidence. Дай AC-by-AC audit status, core go/no-go и full deliverable go/no-go. Не внедряй исправления и не предлагай переработку архитектуры без доказанного нарушения. Не выдумывай замечания для объёма отчёта. Остановись.
```

**Gate:** независимый отчёт с фактическими основаниями, no unresolved blockers/high-impact issues for release; при наличии замечаний обязательны исправления и повторная проверка. Human/visual review не подменяется выводом модели.

## Этап 12 — Исправления и финальное подтверждение

**GPT-6.2 Sol / High. Astra High только для сложного подтверждённого блокера; повторный Astra review критичных исправлений при необходимости.**

```text
Выполни только этап 12. Прочитай latest independent review, AGENTS, SPECIFICATION v3.0, architecture, AC matrix, actual code. Устраняй confirmed blockers/high-impact defects, затем остальные согласованные findings. Один coherent group за turn при необходимости. Минимальные исправления, regression check на каждый баг; не ослабляй требования/thresholds/assertions, не выдумывай результаты и не рефактори unrelated code. Отклонённые findings объясняй evidence, существенные scope changes согласуй.

После исправлений повтори relevant unit/context/integration, infra/dashboard tests, полный core make e2e, manual rehearsal и reset/repeat где доступно; отдельно extra make e2e-extra. Подтверди все 32 AC с actual evidence и актуализируй README, CODE_MAP, progress/results/runbook. Зафиксируй tested commit/working-tree identity, git diff --check, финальный review. Не утверждай готовность без required tests и human/visual gate. Укажи отдельно core meetup ready и full deliverable ready, блокеры, exact reproduction commands/evidence. Остановись, не коммить/пушь source без явного разрешения.
```

**Gate:** actual AC evidence и отсутствующие blockers; core manual + automated demo, readable source/real dashboards, extra отдельно. Код и документация согласованы. Если недоступен Docker/GUI/сеть, пометь точные незакрытые проверки, не называй проект полностью проверенным.

---

## Дополнительные промпты

### A. Исправление конкретных замечаний промежуточного review

**Sol High; Astra High только для сложного подтверждённого defect.**

```text
Прочитай AGENTS.md, релевантные разделы ТЗ v3.0, progress и согласованные замечания: [вставить IDs, file:line, evidence]. Исправь только подтверждённые проблемы в этом scope. По возможности воспроизведи их focused test/check, внеси минимальное исправление, запусти failing test и relevant regressions. Не ослабляй требования/тесты, не добавляй speculative abstractions. Обнови acceptance evidence/CODE_MAP при необходимости, проверь diff. Верни resolved/unresolved findings, exact commands/results/blockers. Остановись до следующего этапа.
```

### B. Восстановление контекста после compaction / в новом thread

**Sol Medium для восстановления, затем модель текущего этапа.**

```text
Восстанови контекст проекта из репозитория. Прочитай AGENTS.md, docs/PROGRESS.md, docs/IMPLEMENTATION_PLAN.md, docs/ACCEPTANCE_CRITERIA.md, docs/CODE_MAP.md и релевантные части SPECIFICATION.md v3.0/ARCHITECTURE.md. Проверь git status/diff и последние проверенные artifacts. Определи утверждённый текущий этап, фактические выполненные/неисполненные AC, blockers и следующую команду проверки. Если docs и рабочее дерево расходятся, укажи расхождение. Не переанализируй утверждённую архитектуру без необходимости, не меняй код. Верни краткий отчёт и точный следующий промпт.
```

### C. Эскалация конкретного технического блокера

**Sol High → Astra High если root cause не найден.**

```text
Проанализируй только этот блокер: [симптом, AC, failing command, краткая ошибка, проверенные гипотезы]. Изучи relevant code/test, документацию pinned versions и ADR. Найди root cause с минимальным воспроизведением; предложи наименьшее совместимое исправление, не меняя утверждённую архитектуру. Если реализация явно разрешена, внеси изменение и запусти focused regression и relevant integration checks; иначе верни diagnosis/fix proposal. Запиши evidence. Не переходи к другим этапам.
```

### D. Если реализация уже начата по v2.0 — миграционный анализ

**Astra High; read-only.**

```text
Мы изменили концепцию митапа. Источник истины теперь docs/SPECIFICATION.md v3.0 и новый AGENTS.md. Изучи их полностью, затем existing repository, старые plan/AC/progress и реальные результаты тестирования. Не редактируй и не удаляй код в этом turn.

Определи, что можно сохранить без изменения (Gradle, business skeleton, GitOps, Config Server/Bus, WireMock status, infra/metrics), что нужно переделать (case3 Unleash/payment routing → simple DB boolean + background aggregation/orders, case4 limit 500→100, core vs extra, dashboards/k6/commands/evidence) и что является устаревшим и подлежит удалению после согласования. Не переписывай рабочие части ради единообразия. Укажи безопасную миграцию данных/схем, если уже существуют локальные DB, без destructive reset по умолчанию. Сопоставь старые проверки с новыми AC-01..32; старый PASS не переносить автоматически, если изменились требования. Подготовь минимальный migration plan, обновлённый milestone order и список потенциальных breaking changes. Остановись для моего утверждения.
```

### E. Отдельное ревью читаемости перед публичным показом

**Sol Medium/High, затем человек подтверждает.**

```text
Выполни read-only educational code review трёх core cases. Используй docs/CODE_MAP.md, AGENTS.md и реальные source/YAML. Пройди указанный маршрут файлов по каждому кейсу как Junior, который впервые видит Argo CD, Cloud Bus и Feature Toggles. Проверь, что файлы существуют, относятся к запущенному образу/реальным live Git repo, видны основные settings и не нужно читать лишние abstractions. Найди только конкретные проблемы читаемости: неоднозначные имена, скрытые настройки, unnecessary wrappers/templates, слишком длинная цепочка вызовов, бесполезные комментарии, неясные transaction boundaries. Предложи минимальные изменения без ухудшения correctness. Укажи файлы/строки и что нужно открыть во время демонстрации. Не редактируй source. Отдельно проверь dashboard links/first viewport при наличии GUI; иначе явно укажи, что нужно проверить вручную.
```

## Что проверять после каждого этапа

- Diff соответствует requested scope и архитектуре одного приложения; нет лишних сервисов/слоёв.
- Код и YAML — реальные, доступны для объяснения, CODE_MAP обновлена; автоматизация не скрывает механизм.
- Тесты действительно запускались, evidence доказывает runtime behavior; нет скрытых FAIL/BLOCKED/NOT RUN.
- Все affected AC остаются в плане, thresholds не ослаблены без согласования.
- Core демонстрации не зависят от extra Watcher/optional Admin; данные и предыдущие evidence сохранены.

Главный принцип: использовать более дорогую модель для архитектурной корректности и независимого review, а реализацию выполнять на Sol с явными требованиями и фактическими проверками. Контекст хранится в репозитории, а не только в истории thread.
