# AGENTS.md — Production Configuration Lab v3.0

**Последнее решение пользователя: Production Alignment & Simplification.** Актуальный контракт — `docs/LOCAL_SIMPLIFICATION.md`, `README.md`, `docs/demo-runbook.md`. Он имеет приоритет над прежними требованиями к Make targets, bootstrap/build/reset, kind load, manual markers и watcher-dashboard. Только локальный Docker Registry и release pipeline; GitHub repos прежние; четыре dashboards (без watcher). `make demo CASE=1|2|3` автоматизирует fixture/load/evidence, но Git push, ручной Bus Refresh и PUT флага выполняет оператор. `up` не изменяет Git/данные, `release` выполняет обычный push только в разрешённый GitOps repo и seed пустого согласованного repo, `reset`/`e2e` явные. Сохранить LKG, validation, security, transaction correctness и реальные проверки. Не выдавать интерактивный demo за полный E2E. Не менять удалённые репозитории и кластер в процессе статического применения patch; запуск release/reset/e2e согласовать. Старые PASS не подтверждают эту редакцию.


**Уточнение этапа 09.** Пользователь повторно подтвердил: Watcher не выполнять. Командный контракт/E2E/нагрузки относятся только к кейсам1–3; watcher-enable/case4/e2e-extra не поставляются. Пятый inactive dashboard этапа08 остаётся информационным.

**Уточнение этапа 08 от 2 декабря 2026.** По последнему заданию поставляются четыре core dashboards и пятый информационный `lab-watcher`, явно INACTIVE/No data в prod. Это возвращает только dashboard, без Watcher, overlay, stage 07 или extra E2E; AC-17 остаётся исключённым (NOT RUN).


**Утверждённая миграция от 2 декабря 2026.** Git sources — `Sheventon/production-config-gitops` и `Sheventon/production-config-properties` на GitHub. Пользователь разрешил обычные commit/push в эти два lab repo. Основной исходный репозиторий не коммитить. Case2 использует отдельные `case2-change` (Git commit/push) и `case2-refresh` (локальный защищённый `POST /actuator/busrefresh/production-config-demo:**`). Стандартный Bus AMQP/RabbitMQ доставляет событие обеим JVM. До refresh running policy прежняя. Grafana показывает Git push и Bus Refresh отдельно. Gitea, Config Monitor, `/monitor`, webhook, Smee, tunnel, reverse proxy и Actions Runner исключены. Отсутствие webhook не является блокером. Уникальные Bus IDs, RefreshScope, immutable snapshot, LKG, validation и реальные HTTP timeout/retry проверки сохраняются. Этот абзац имеет приоритет над историческими упоминаниями ниже.

**Утверждённое изменение объёма от 2 декабря 2026.** Пользователь согласовал кейсы 1–3 и исключил кейс 4. Watcher, watcher-only overlay, Kubernetes Config starter, пятый dashboard, extra scripts и extra-проверки исключены из поставки. Этап 07 пропускается. AC-17 сохраняет номер для трассировки и исключён из приёмки решением пользователя, его статус NOT RUN. Для AC-18/20/21/23/25/28 применяется объём трёх кейсов. Полная поставка и готовность к митапу оцениваются по 31 применимому AC. Это изменение имеет приоритет над сохранившимися упоминаниями extra в исходном тексте.

## Назначение и источники требований

Это учебный Spring Boot проект для публичного технического митапа (Junior — Architect), а не production-платформа интернет-магазина. Приоритеты: реальная работоспособность, корректность, простота объяснения, наглядность, воспроизводимость. Ровно один business JAR/image, один активный Deployment, две реплики. Три основных интерактивных кейса в одном `prod` режиме: GitOps rollout, Config Server + Bus refresh, PostgreSQL operational toggle для фоновой работы. Четвёртый watcher-only кейс — дополнительный: поставляется отдельно проверяемым, но не блокирует основной стенд. Unleash, создание платежей и платёжная маршрутизация исключены из v3.0.

- `docs/SPECIFICATION.md` v3.0 — утверждённый источник требований, AC-01..AC-32. Не менять/ослаблять без разрешения пользователя.
- `docs/CODEX_PROMPTS_RU.md` v3.0 — этапы и границы работ; модель выбирает пользователь в интерфейсе Codex.
- `docs/ARCHITECTURE.md`, `docs/adr/` — утверждённая архитектура, владельцы конфигурации, существенные решения.
- `docs/IMPLEMENTATION_PLAN.md`, `docs/ACCEPTANCE_CRITERIA.md`, `docs/PROGRESS.md` — этапы, проверки/доказательства, текущий статус, блокеры, следующий шаг.
- `docs/CODE_MAP.md` — карта настоящих файлов и символов для публичного показа; `docs/versions.md` — проверенные версии; `docs/metrics.md` — метрики и запросы.
- `docs/demo-runbook.md`, `docs/results.md`, `docs/limitations.md`, `artifacts/<run-id>/` — инструкции, результаты реальных прогонов и ограничения.

Последние явно утверждённые решения пользователя имеют приоритет. При конфликте файлов сообщить о нём; не продолжать по устаревшему ТЗ 2.0. Перед этапом прочитать релевантные разделы ТЗ, progress, AC и архитектуру; полный документ — на этапе 00 и финальном аудите. Не перечитывать весь репозиторий при каждом изменении.

## Рабочий процесс

- Выполнять только запрошенный этап. В начале кратко определить scope, AC, затрагиваемые файлы и проверки. Не переходить автоматически к следующему этапу. Сохранять несвязанные изменения пользователя.
- Предпочитать самое простое целостное решение, покрывающее требования. Не перепроектировать утверждённые решения без конкретного блокера. Не расширять бизнес-домен, не вводить лишние сервисы/модули/зависимости.
- Проверять GA-артефакты и совместимость на фактических версиях; pin versions, wrapper checksum, dependency locks, no SNAPSHOT/latest. Не отключать compatibility verifier. Документировать отклонения, согласовывать существенные изменения.
- Реализацию каждого механизма сопровождать тестами и базовыми реальными метриками сразу. После изменений запускать релевантные тесты, проверять diff, `git diff --check`, устранять дефекты, обновлять CODE_MAP/AC/progress. Не ослаблять assertions/thresholds молча.
- Статусы только PASS / FAIL / BLOCKED / NOT RUN; PASS требует конкретного выполненного теста/evidence. Успешная компиляция, Git push, событие или health check не доказывают runtime application. Отчёты краткие, на русском языке; длинные логи сохранять в файлы, указывать путь и существенные ошибки.
- Не коммитить основной исходный репозиторий, не пушить внешние remotes, не менять ветки, не удалять данные без явного разрешения. Одобренные lab-команды могут менять только два указанных GitHub lab repo и выделенные lab Kubernetes resources. Проверять kubecontext перед mutating commands. Destructive teardown только с подтверждением `config-lab`.

## Образовательное качество Java и инфраструктуры

- Код будет открыт в IDE перед аудиторией. Основной путь каждого кейса должен быть понятен Junior-разработчику при последовательном чтении примерно 3–7 реальных содержательных файлов (ориентир, не жёсткий LOC/class limit). `docs/CODE_MAP.md` фиксирует эти файлы, конкретные символы, live clone paths, команды и dashboard UIDs. Поддерживать его актуальным.
- Java 25, records для DTO и immutable snapshots; обычные JPA entities; constructor injection; feature packages, тонкие controllers, небольшие cohesive methods, говорящие имена, явные transaction boundaries, Bean Validation. Предпочитать стандартные Spring и Kubernetes механизмы.
- Не создавать interface на каждый service, speculative abstractions, фабрики/адаптеры без необходимости, generic configuration/feature flag framework, CQRS, Saga, Event Sourcing, универсальный scheduler, redundant DTO mappings. Не склеивать несвязанные responsibilities ради сокращения количества файлов. Комментарии объясняют неочевидные решения, а не повторяют код.
- Argo CD Application, Kustomize overlays, Deployment, Spring server/client YAML должны быть короткими и явными. Не прятать ключевую настройку за цепочкой Helm templates или генераторов. Upstream Helm charts допустимы для установки инфраструктуры; не копировать их в demo-код.
- Никаких отдельных «упрощённых классов для слайдов». Показываем файлы, реально используемые запущенным приложением. Seed Git repo не заменяет live clone; ручное изменение выполняется в настоящем рабочем репозитории. Скрипт автоматизации должен использовать тот же Git/API механизм, что и ручной показ.
- Не жертвовать validation, thread safety, transaction correctness, error handling и meaningful tests ради краткости. Читаемость — отдельный human review, а не автоматический лимит строк.

## Инварианты конфигурации и бизнес-логики

- GitOps owns startup/infra settings; Config Server owns status policy в prod; PostgreSQL `feature_flags` owns `report-generation-enabled`; watcher-only ConfigMap owns report limit; Secrets own credentials. Не дублировать динамические ключи через env/CLI/другие источники. Использовать реальные Argo CD/GitHub, Config Server/Bus/RabbitMQ, PostgreSQL; WireMock только для read-only external status API.
- Case1: Git commit → Argo reconciliation → Rolling Update, actual heap 256→512, imageID прежний, два новых UID. Case2: защищённый локальный Bus Refresh/RabbitMQ и фактический Feign timeout/retry; Case3: настоящий flag REST API и local DB polling, no Spring refresh. Case2/3/4 сохраняют UID и JVM start time в измеряемом интервале. Watcher mode switch учитывается отдельно.
- Runtime policy: immutable record + validation + atomic publication; `@RefreshScope` candidate, stable effective singleton с LKG, event order verified. Один snapshot на всю операцию/все attempts. Не предполагать rebind record/Feign/пула. Не пересоздавать scheduler, Hikari и flag cache. Distinguish delivered/effective revision; SHA не metric label. UNKNOWN != SUCCESS; only bounded GET retries, no hidden retries.
- Toggle: один boolean в существующей business DB, authorized admin API, monotonic revision, local immutable snapshot + bounded polling. Unknown/uninitialized/stale → effective OFF для некритичных jobs. Sync failure не обновляет freshness. Не делать network/DB read за флагом на каждом business request. Scheduler проверяет effective flag до batch; уже допущенный batch может завершиться. После convergence+drain новые batch не начинаются.
- Background aggregation: actual SQL, bounded batches, shared DB resources, atomic claim/aggregate/mark in one transaction, concurrency-safe across replicas, no double count/lost backlog. `FOR UPDATE SKIP LOCKED` или доказуемый эквивалент; clear transaction boundary. Resume с прежними limits. No fake contention, `pg_sleep`, artificial business-path latency, unbounded work. Факт улучшения подтверждается измерением, а не предположением.
- Security/lifecycle: bounded inputs/work/timeouts; no secrets/tokens/PII/raw Environment in logs/metrics; protected mutation endpoints, local-only ports, minimal RBAC. Liveness не зависит от DB/Config/RabbitMQ/mock; readiness и shutdown корректны, graceful batch drain/rollback. Не обещать production HA/security на локальном kind.

## Проверки, Grafana и Live Demo

- JUnit Jupiter, AssertJ, Mockito, Testcontainers; observable behavior, negative paths, concurrency, real HTTP timeouts, actual two-Pod integration. Bounded polling вместо sleep как единственного assertion. Не заменять unexecuted E2E unit-тестом.
- Real Micrometer/Prometheus samples, per-Pod scrape, KSM, valid PromQL, real Alertmanager firing/recovery. No fake series or high-cardinality labels. Missing data ≠ zero/success. Distinguish actual committed orders, batches/rows processed, skipped ticks, in-flight, backlog, cache age and effective flag. Проверять actual values, не только configs.
- Grafana automatically provisioned: 4 core dashboards + optional watcher dashboard. First viewport 1920x1080 — крупные KPI и 2–3 ключевых графика, читаемые legends/units, visible change annotations, diagnostics ниже. Не подменять реальные dashboard data иллюстрациями. Проверять actual panels/API/query и визуальную читаемость.
- Поддерживать manual IDE Git edit→commit→push (cases1/2) и authorized PUT (case3) наряду с Makefile automation. Оба пути используют одни реальные механизмы. Core cases на одном заранее запущенном prod стенде, no rebuild/reinstall/mode switch between them.
- Evidence per expected Pod: actual UID, JVM start, imageID, effective values, T0/T2/T3, case3 drain T4, k6 offered/achieved rate/dropped iterations, before/after windows. Unexpected Pod replacement в hot-reload interval = fail/inconclusive. Сохранять artifacts после reset. Не выдумывать timing, screenshots, test success или metrics. При недоступности Docker/сети/ресурсов фиксировать конкретный blocker и команды повторной проверки.

## Definition of Done

Этап завершён, только если scoped code, tests, docs/CODE_MAP и фактическая evidence согласованы. Core meetup ready — три интерактивных кейса (включая rollback/reset) реально прогнаны на одном стенде, все core AC выполнены, понятность исходников и Grafana проверены. Full deliverable ready — также отдельная проверка extra Watcher. Чётко различать эти статусы. При непройденной обязательной проверке не заявлять готовность; сообщить remaining gaps. Не придумывать причины для рефакторинга и не менять спецификацию ради зелёного отчёта.
