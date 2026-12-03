# Техническое задание — Production Configuration Lab

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


**Уточнение этапа 09.** Пользователь повторно подтвердил: Watcher не выполнять. Командный контракт/E2E/нагрузки относятся только к кейсам1–3; watcher-enable/case4/e2e-extra не поставляются. Пятый inactive dashboard этапа08 остаётся информационным.

**Уточнение этапа 08 от 2 декабря 2026.** По последнему заданию поставляются четыре core dashboards и пятый информационный `lab-watcher`, явно INACTIVE/No data в prod. Это возвращает только dashboard, без Watcher, overlay, stage 07 или extra E2E; AC-17 остаётся исключённым (NOT RUN).


**Утверждённое изменение объёма от 2 декабря 2026.** Пользователь согласовал кейсы 1–3 и исключил кейс 4. Watcher, watcher-only overlay, Kubernetes Config starter, пятый dashboard, extra scripts и extra-проверки исключены из поставки. Этап 07 пропускается. AC-17 сохраняет номер для трассировки и исключён из приёмки решением пользователя, его статус NOT RUN. Для AC-18/20/21/23/25/28 применяется объём трёх кейсов. Полная поставка и готовность к митапу оцениваются по 31 применимому AC. Это изменение имеет приоритет над сохранившимися упоминаниями extra в исходном тексте.

**Версия: 3.0.** Полностью заменяет ТЗ 2.0. Митап: «Один YAML до катастрофы: как менять конфигурацию в production». Результат — работающий проект, а не набор примеров кода, каркас или описание архитектуры. Использовать вместе с `AGENTS.md` и `docs/CODEX_PROMPTS_RU.md` версии 3.0.

## 1. Цель и границы

На одном Spring Boot приложении интернет-магазина показать три основных сценария изменения конфигурации **в реальном времени под нагрузкой**, с открытием настоящего исходного кода, Git-репозиториев и Grafana:

1. **GitOps + Argo CD + ConfigMap + Rolling Update:** изменить максимальный heap JVM и лимит памяти контейнера без изменения Docker-образа.
2. **Spring Cloud Config + Spring Cloud Bus:** при деградации read-only API статуса платежей обновить timeout и retry без пересоздания Pod.
3. **Operational Feature Toggles + PostgreSQL:** при конкуренции фоновых задач и оформления заказов за ресурсы БД временно отключить агрегацию статистики, затем возобновить её без refresh Spring-контекста и рестарта.
4. **Дополнительный кейс — GitOps + ConfigMap + Spring Cloud Kubernetes Configuration Watcher:** изменить прикладной лимит без Config Server и Bus. Реализовать и проверить отдельно; он не должен быть необходим для запуска, репетиции или успешного проведения трёх основных демонстраций. Допустимо показывать его записью собственного прогона.

Три основных кейса выполняются на одном заранее поднятом стенде, в одном режиме `prod`, без переустановки инфраструктуры, изменения активного профиля или пересборки business image между ними. Ровно один бизнес-JAR, один business image, один активный Deployment из двух реплик. Config Server и при необходимости Admin Server — инфраструктурные приложения. Внешний API имитирует один WireMock. Нет реальных платежей, персональных данных или подключения к реальным внешним платёжным системам.

**Это учебная сравнительная лаборатория, а не образец production-архитектуры одного приложения.** Успех измеряется работоспособностью, технической корректностью, объяснимостью и воспроизводимостью. Никакой искусственной симуляции refresh, GitOps, метрик или нагрузки. Корректность важнее сокращения количества строк.

### 1.1. Что исключено из предыдущей версии

- Unleash, SDK, отдельный feature flag server, targeting, stickiness, A/B testing, percentage rollout, два платёжных провайдера.
- Создание платежей, выбор провайдера, платёжная идемпотентность, состояния списания, автоматический failover платежей. Оставить только read-only получение статуса от mock API.
- Отдельные Order/Payment/Report микросервисы, отдельный worker Deployment, frontend, универсальный движок правил, enterprise DDD/CQRS/Saga/outbox и production HA всех инфраструктурных компонентов.
- Обязательная установка Spring Boot Admin. Он допускается исключительно как дополнительный профиль, не блокирующий основной стенд. Unleash и OpenFeature обсуждаются в теории, а не реализуются.

Не обещать zero downtime, фиксированное улучшение latency, MTTR или мгновенную сходимость. Числа в сценариях — настройки стенда и ориентиры, а не результаты. Не заменять неподтверждённую работоспособность успешной компиляцией или красивым графиком.

## 2. Стек и контроль версий

Сохранить ранее согласованный стек; не добавлять новые зависимости без конкретной потребности.

| Область | Требование |
|---|---|
| Java | 25, records для DTO и immutable snapshots, без Lombok и Kotlin в production-коде |
| Gradle | 9.9.3 как согласованная версия-кандидат; Wrapper, Java toolchain 25, multi-module только для реальных приложений, единое управление версиями |
| Backend | Spring Boot 4.1.3, `spring-boot-starter-webmvc`, Spring MVC/Tomcat, Bean Validation, Spring Security для защищённых операторских/management endpoints |
| Spring Cloud | BOM `org.springframework.cloud:spring-cloud-dependencies:2025.1.4`, ожидаемый Config 5.0.6; конкретные Commons/Bus/Stream/OpenFeign/Kubernetes определяет BOM |
| DB | PostgreSQL 16+ с закреплённым tag, Spring Data JPA для обычных CRUD-операций, Liquibase, `ddl-auto: validate`; небольшой явный SQL/JdbcClient для конкурентной пакетной обработки допустим |
| HTTP | Spring Cloud OpenFeign; реальные per-operation timeout options для read-only status API |
| GitOps | Argo CD, два GitHub repo пользователя, Kustomize; Helm/официальные manifests для установки инфраструктуры |
| Config | Spring Cloud Config Server + Client, Spring Cloud Bus AMQP, RabbitMQ |
| Feature Toggles | PostgreSQL business DB, собственный boolean toggle, операторский REST API, локальный кэш; без нового сервиса/SDK |
| Mock | WireMock standalone, один status API + Admin API для fault injection |
| Monitoring | Actuator, Micrometer, Prometheus, Grafana, kube-state-metrics, Alertmanager |
| Extra | Spring Cloud Kubernetes Configuration Watcher только в дополнительном режиме; Spring Boot Admin 4.1.5 опционально |
| Environment | Docker, kind, kubectl, Helm, Kustomize, Git, Bash/Make, macOS ARM64 и Linux/AMD64 при наличии совместимых образов |
| Tests | JUnit Jupiter (JUnit 5 API или совместимая версия под Boot BOM), Mockito, AssertJ, Testcontainers, k6 |

Версии выше перенесены из ранее утверждённого стека, а не подтверждены запуском в рамках этого документа. Этап 00 проверяет документацию и риски; этап 01 реально разрешает GA артефакты, проверяет совместимость JDK/Gradle/Spring, контейнерные архитектуры и startup smoke. Не выключать compatibility verifier. При реальном конфликте предложить ближайшую совместимую GA patch-версию, обосновать и получить согласование для существенного отклонения. Не использовать SNAPSHOT, `latest`, плавающие chart tags, произвольное форсирование Cloud modules поверх BOM. Зафиксировать wrapper checksum, dependency locks, image/chart versions и по возможности digest. Фактическая матрица в `docs/versions.md`, README и `versions.env`/version catalog.

## 3. Архитектура и владение настройками

```mermaid
flowchart TD
  K6[k6] --> SVC[Kubernetes Service]
  SVC --> P1[Demo Pod A]
  SVC --> P2[Demo Pod B]
  P1 --> DB[(PostgreSQL: orders, reports, flag)]
  P2 --> DB
  P1 --> W[WireMock status API]
  P2 --> W
  OP[Operator REST API] --> SVC
  G1[GitHub: production-config-gitops] --> AR[Argo CD]
  AR --> K[Kubernetes API]
  K --> P1
  K --> P2
  G2[GitHub: production-config-properties] --> CS[Config Server]
  LOCAL[Local authorized POST busrefresh] --> CS
  CS --> MQ[RabbitMQ / Cloud Bus]
  MQ --> P1
  MQ --> P2
  P1 -->|Config Data HTTP| CS
  P2 -->|Config Data HTTP| CS
  PR[Prometheus] --> P1
  PR --> P2
  PR --> KSM[kube-state-metrics]
  GF[Grafana] --> PR
  PR --> AM[Alertmanager]
  K -.-> CW[Optional Configuration Watcher]
  CW -.->|HTTP refresh in watcher-only| P1
  CW -.->|HTTP refresh in watcher-only| P2
```

В каждой JVM фоновые задачи и локальный кэш toggle принадлежат тому же приложению, что и пользовательские endpoints. Нет сетевого запроса за флагом или к Config Server при каждом бизнес-вызове. В основном режиме Config Client/Bus активны; Kubernetes runtime config source отключён. В `watcher-only` режиме наоборот. Только один активный Deployment и один Service. Диагностические endpoints доступны оператору, но не внешней сети.

| Ключ/сущность | Авторитетный источник | Применение |
|---|---|---|
| `JAVA_TOOL_OPTIONS`, requests/limits, replicas, profiles и bootstrap URLs | GitOps repo → ConfigMap/Deployment | Старт новой JVM / rollout |
| `demo.status-policy.*`, безопасный logging level | Config repo (prod) | Config Client + Bus refresh + immutable snapshot |
| `report-generation-enabled` | Таблица `feature_flags` | Polling → локальный snapshot → проверка перед batch |
| Статические batch size/interval, cache poll/stale bounds, worker concurrency | GitOps/bootstrap config либо локальный startup default (один владелец) | Старт приложения; не переключать их для получения эффекта в кейсе 3 |
| `demo.report.revision`, `demo.report.max-page-size` | Стабильная runtime ConfigMap в watcher-only; в prod только локальный baseline | Watcher → Spring refresh → effective snapshot |
| DB/Git/RabbitMQ credentials, operator token | Kubernetes Secrets | Bootstrap; rotation вне scope |
| Заказы, backlog, агрегированная статистика | PostgreSQL business tables | Транзакции, не конфигурация |

Не дублировать dynamic key в ConfigMap env, Git config repo и CLI. Проверить precedence. Не считать Git SHA эквивалентом applied revision. Не связывать liveness с общими внешними системами.

## 4. Структура и читаемость проекта

Рекомендуемая структура (имена можно адаптировать с сохранением очевидных границ):

```text
production-config-lab/
  AGENTS.md
  README.md
  Makefile
  settings.gradle(.kts)
  build.gradle(.kts)
  gradle/libs.versions.toml
  gradle/wrapper/...
  gradlew, gradlew.bat
  apps/
    demo-app/
    config-server/
    admin-server/                 # только при необходимости, optional
  infra/
    kind/cluster.yaml
    argocd/application.yaml
    charts/                       # pinned values, не копировать upstream chart sources
    bootstrap/                    # namespaces, secrets, DB init
    wiremock/                     # реальные baseline/fault mappings
    monitoring/
      prometheus/
      grafana/datasources/
      grafana/dashboards/
      alertmanager/
    watcher/                      # optional
  repo-seeds/
    gitops/
      base/
        deployment.yaml
        service.yaml
        kustomization.yaml
      overlays/prod/
      overlays/watcher-only/
    config/
      application.yml
      production-config-demo-prod.yml
  load-tests/
    smoke.js
    case1-gitops.js
    case2-config-server.js
    case3-feature-toggles.js
    case4-watcher.js
  scripts/
    bootstrap.sh, preflight.sh, ports.sh, reset.sh, teardown.sh
    demo/                         # небольшие команды и проверки
  docs/
    SPECIFICATION.md
    CODEX_PROMPTS_RU.md
    ARCHITECTURE.md
    IMPLEMENTATION_PLAN.md
    ACCEPTANCE_CRITERIA.md
    PROGRESS.md
    CODE_MAP.md
    versions.md, demo-runbook.md, troubleshooting.md
    metrics.md, results.md, limitations.md
    adr/
  versions.env
  .env.example
  .gitignore
```

`repo-seeds` используются для начального наполнения двух **реальных** remote Git repos GitHub. `.lab/repos/gitops-demo` и `.lab/repos/config-demo` — настоящие рабочие clones с настроенным remote; их путь и URL показывать в README и CODE_MAP. Во время интерактивного показа редактируются именно рабочие clones, а не seed, не временный сгенерированный манифест и не Kubernetes вручную. Не коммитить `.lab/` и credentials в исходный репозиторий. Seed и baseline live repo должны быть согласованы.

### 4.1. Java-код для публичного показа

Пакеты по функциональности: `workload`, `status`, `orders`, `reports`, `flags`, `config`, `observability`, при необходимости небольшой `common`. Названия описывают назначение, не паттерн ради паттерна. DTO records, обычные JPA entities, constructor injection, тонкие controllers, явные сервисы и транзакции. Валидация входа, понятные сообщения ошибок, минимальное число dependencies.

Не создавать отдельный Java interface для каждого сервиса, фабрики/адаптеры/стратегии без альтернативной реализации, generic `ConfigurationManager<T>`, reflection-based framework или собственный scheduler. Не создавать универсальную библиотеку только для двух snapshots. Не дублировать рабочий код в «упрощённых demo classes». Код, открываемый в IDE, — именно тот, который собран в запущенный образ. Нетривиальные concurrency/lifecycle решения объяснить коротким комментарием или ADR. Допустимы небольшие дополнительные классы для тестируемости и корректности.

Основной путь каждого кейса должен прослеживаться примерно по 3–7 содержательным файлам, не считая build, тестов и вспомогательной инфраструктуры. Это ориентир для human review, не повод искусственно склеивать классы. Каждый критичный механизм должен быть доступен без переходов по длинной цепочке посредников.

### 4.2. Обязательный CODE_MAP.md

Для каждого из трёх основных кейсов: цель, 3–7 ключевых реальных файлов со ссылками/путями, порядок открытия, краткая ответственность каждого, конкретные символы/поля, источник изменения, соответствующий dashboard UID и команды ручного/автоматического запуска. Отдельно карта optional watcher. Пример ожидаемого маршрута:

- Case 1: `infra/argocd/application.yaml` → рабочий `kustomization.yaml`/heap patch → `deployment.yaml` → Argo CD UI.
- Case 2: `ConfigServerApplication.java` → server YAML → client YAML → live config repo `production-config-demo-prod.yml` → candidate/effective policy → `PaymentStatusService`.
- Case 3: Liquibase changeSet для toggle → `FeatureFlagService` → `ReportGenerationJob` → `ReportService` (batch transaction) → admin API.

Kustomize overlays должны быть короткими, понятными; essential settings не скрывать за многоуровневой templating. Upstream Helm charts для инфраструктуры не требуется разбирать на митапе. Если в Code Map есть ссылка на сгенерированный/live файл — указать, как он получается и где лежит его исходник. Карта должна соответствовать текущему коду после каждого этапа.

## 5. API, данные и общие сервисы

### 5.1. Контракты

Все данные синтетические. Ограничить входные параметры. JSON error contract без stack trace/секретов. Без публичного ingress.

| Метод/путь | Назначение |
|---|---|
| `GET /api/demo/work?durationMs=100` | Case 1: ограниченная CPU/allocation работа, duration 0..500ms, ограниченная память на запрос; 200, podUid, maxHeapBytes, checksum, elapsedMs. Никакого memory leak. |
| `GET /api/demo/payment-status/{externalId}` | Case 2: read-only реальный вызов WireMock. 200 KNOWN или 202 UNKNOWN при timeout/transient failure. Body: externalId, status, attempts, effectiveRevision, elapsedMs. Никакого создания платежа. |
| `POST /api/orders` | Case 3: запись синтетического заказа в PostgreSQL и 201 после успешного commit. Body: category (ограниченный список), amountMinor (положительный long, ограничить), quantity (ограничить). Ответ orderId, status=CREATED, podUid. Без external network call. |
| `GET /api/orders/{orderId}` | Чтение существующего заказа, 404 если отсутствует; полезно для smoke/verification. |
| `GET /internal/admin/flags/report-generation-enabled` | Авторизованное чтение authoritative enabled/revision/updatedAt. |
| `PUT /internal/admin/flags/report-generation-enabled` | Авторизованная установка `{ "enabled": false }` или true; ответ persisted enabled/revision/updatedAt. Только известный flag key; 400 при неверных данных, 503 при недоступной БД. |
| `GET /api/demo/reports?limit=1000` | Case 4: фактически возвращаемые строки отчёта, requestedLimit/effectiveLimit/returnedCount/revision, ограниченный список (до 1000). |
| `GET /internal/demo/state` | Защищённая per-Pod диагностика, UID/name, JVM start time, actual max heap, mode, effective status policy/revision, received revision/SHA если доступен, flag enabled/revision/cache age/sync status и активная report policy. Только фактические значения. |
| `/actuator/health`, `/actuator/health/liveness`, `/actuator/health/readiness`, `/actuator/prometheus`, `/actuator/info` | Operational health и metrics. `POST /actuator/refresh` только watcher-only/контролируемая диагностика; busrefresh на Config Server. |

В `watcher-only` status endpoint либо явно неактивен (например 503 с объяснением режима), либо использует локальный безопасный baseline; не обращается к Config Server. Проверять contract. Не создавать псевдо-платёжный домен. Запросы к БД/HTTP имеют разумные timeout; UI не требуется. Admin API не должен быть доступен без авторизации. Для lab достаточно отдельного операторского token из Secret и Spring Security; не хранить token в коде, не выводить в обычные логи. Настроить доступ scrape/probes и watcher по назначению.

### 5.2. БД

Liquibase migrations создают:

- `orders`: id, category, quantity, amount_minor, created_at, report_processed (или эквивалент явной отметки обработки). Индекс для выборки необработанных заказов; обычный PK.
- `sales_summary`: агрегаты по дню/категории (count, sum_amount_minor или эквивалент), уникальный ключ группировки. Нужны реальные обновления по результатам batch, а не декоративные данные.
- `feature_flags`: name PK, enabled NOT NULL, revision BIGINT NOT NULL, updated_at. Baseline flag `report-generation-enabled=true`, revision=1; Liquibase seed или идемпотентный bootstrap. Unknown flag/пустой кэш не включает работу.

Допускается немного иной простой schema, если это делает batch понятнее и сохраняет атомарность claim + aggregate + mark processed. JPA для простых orders/flags CRUD; для `FOR UPDATE SKIP LOCKED` и агрегации разрешён компактный SQL/JdbcClient вместо искусственной ORM абстракции. Миграции и seed детерминированны. Не делать `TRUNCATE`/удаление при работающей нагрузке; подготовка backlog добавляет новые синтетические orders ограниченным числом, не ломает уже накопленные данные. Business DB использует отдельного ограниченного пользователя.

### 5.3. WireMock и деградация

Один read-only endpoint `GET /provider/status/{id}`: baseline 200 `{ "status": "KNOWN" }` с небольшой фиксированной задержкой (например 50ms); fault 200 с fixed delay 6000ms. Fault on/off через реальный WireMock Admin API с локальным доступом, без перезапуска приложения. Baseline mapping и fault patch читаемы и версионируемы. Контролировать mock journal и фактическое число attempts, достаточный async/worker pool и bounded journal, не допускать непредусмотренной перегрузки mock. Сброс журнала только в согласованном окне без нагрузки. Не заменять HTTP задержку sleep в бизнес-коде.

## 6. Кейс 1 — GitOps / JVM Heap

### 6.1. Изменение

В результате заранее проведённого sizing требуется больший heap. Не утверждать, что увеличение heap само по себе лечит GC/утечку памяти. Настройка:

```diff
- JAVA_TOOL_OPTIONS: "-Xmx256m"
+ JAVA_TOOL_OPTIONS: "-Xmx512m"
```

```diff
 resources:
   limits:
-    memory: 512Mi
+    memory: 1Gi
```

Requests подобрать с учётом non-heap, startup и surge. Один business image, две реплики. `maxSurge: 1`, `maxUnavailable: 0`, `terminationGracePeriodSeconds: 60`, разумный progressDeadlineSeconds и при необходимости minReadySeconds. Не включать HPA, мешающий фиксированному lab replica count. Не использовать изменение ресурса in-place как способ обновить явно заданный JVM -Xmx.

В GitOps repo Kustomize `configMapGenerator` создаёт startup ConfigMap с hash suffix, `envFrom.configMapRef` переписывается; изменение ссылки/limits меняет Pod template. Argo CD Application отслеживает prod overlay, automated sync и selfHeal, prune только в lab scope с безопасным порядком (например PruneLast, проверить). GitOps управляет Deployment/ConfigMap, Kubernetes controller делает rollout. Нельзя вручную `kubectl apply` или `rollout restart` вместо этого механизма.

### 6.2. Проверка и интерактивный маршрут

`make case1-prepare` возвращает baseline и сохраняет начальный inventory. `make load CASE=1` запускает непрерывную нагрузку к Service. В IDE открыть реальный clone GitOps, изменить heap и memory limit, сделать обычный commit/push. Argo CD сам обнаруживает изменения через периодическую reconciliation. `make case1-change` делает **тот же** Git diff/push для автоматической репетиции; не заменяет механизм.

`make case1-verify` проверяет новый ReplicaSet, оба новых Pod UID, изменённый actual `Runtime.maxMemory()` (допуск для округления), фактический limit, тот же imageID, readiness, uptime/start timestamps и Argo sync/health. Под нагрузкой оценить HTTP/network errors, p95, RPS/dropped iterations, graceful shutdown. Цель low-load rehearsal — отсутствие rollout-induced ошибок, не абсолютная гарантия. `make case1-rollback` возвращает baseline новым Git commit/revert и дожидается Ready. K8s image tag не достаточное доказательство: сравнивать фактический `status.containerStatuses[].imageID`.

## 7. Кейс 2 — Spring Cloud Config + Cloud Bus

### 7.1. Реальный Config Server и доставка

`ConfigServerApplication` с `@EnableConfigServer`, обычный Spring Boot main. Server YAML: публичный GitHub backend https://github.com/Sheventon/production-config-properties.git, default-label main, clone-on-start, force-pull, bounded Git timeout, refreshRate для lab (начать с 0, проверить семантику). Публичное Git-чтение без токенов, отдельный Service 8888. Сервер не зависит от себя. Business Client: обязательный `spring.config.import=configserver:...` в prod, app name `production-config-demo`, профиль prod, label main. Основные настройки видны в коротком server/client YAML.

Стандартный Bus AMQP на сервере и обеих JVM, реальный RabbitMQ. Уникальные Bus IDs, например `production-config-demo:8080:${POD_UID}`, независимые подписки и отдельный lab destination. Основной и единственный обязательный инициатор — операторский `POST /actuator/busrefresh/production-config-demo:**` на Config Server через localhost port-forward с bearer token. После Git commit/push оператор отдельно вызывает refresh. Стандартный RefreshRemoteApplicationEvent проходит через RabbitMQ к обеим JVM, каждая выполняет fetch Config Server. Проверять target/event ID, received/effective SHA/revision и фактический HTTP. Push сам не обновляет running snapshots. Gitea, Config Monitor, `/monitor`, webhook, Smee, tunnel, reverse proxy и Actions Runner исключены. Управляющие endpoints не публикуются в интернет. `busenv` не использовать.

### 7.2. Конфигурационная политика

В настоящем config repo, `production-config-demo-prod.yml`:

```yaml
demo:
  status-policy:
    revision: 1
    connect-timeout: 500ms
    read-timeout: 4s
    max-attempts: 2 # включая первую попытку
    retry-backoff: 100ms
logging:
  level:
    com.example.configdemo.status: INFO
```

After: read-timeout 1s, max-attempts 1, остальные параметры прежние, revision увеличивается. DEBUG для безопасной диагностики metadata допустим, не обязателен в основном показе. Проверка bounds: положительная revision, connect/read 100ms..10s, attempts 1..3, backoff 0..500ms, ограниченный суммарный retry budget. Конкретную допустимую верхнюю границу согласовать в docs/architecture. Read timeout может означать idle timeout, не утверждать строгий wall-clock deadline без соответствующего механизма. Повторять только read-only GET при timeout/допустимых transient errors, не произвольные 4xx. Не допускать скрытые retry на Feign/transport. 202 UNKNOWN — бизнес-результат, не SUCCESS.

### 7.3. Применение без лишней архитектуры

Сохранить показ стандартного `@RefreshScope`, но не делать вид, что он автоматически обновляет всё приложение.

- `StatusPolicy` (record) — immutable snapshot с revision, Duration, attempts/backoff. Полная валидация кандидата.
- `StatusPolicyCandidate` — небольшая non-final refresh-scoped class; читает/биндит необходимые свойства. Не рассчитывать на rebind records. `EffectiveStatusPolicy` — стабильный singleton с `AtomicReference<StatusPolicy>`. При старте обязательный валидный candidate. При refresh после инвалидации scope (например `RefreshScopeRefreshedEvent`, реальный порядок подтвердить тестом) получить новый target, проверить candidate целиком, атомарно опубликовать. При ошибке сохранить Last Known Good, лог/метрика rejected, не фальсифицировать успешное применение. Сериализовать apply, корректно обрабатывать дубли; rollback публикует прежние значения с новой логической revision. Не предполагать автоматическую транзакцию всего Environment.
- `PaymentStatusService` один раз захватывает effective snapshot на операцию и использует его во всех attempts. Входящий запрос не вызывает Config Server. Новый запрос может использовать новую revision, старый in-flight — прежнюю.
- Для реального HTTP timeout использовать стандартный Feign transport `Client.execute` с per-operation `Request.Options` либо другой подтверждённый механизм, обеспечивающий одну политику во всех attempts и общий singleton transport/pool. `spring.cloud.openfeign.client.refresh-enabled` поддерживает refreshable Options/URL в соответствующих версиях, но не заменяет проверку согласованности retry/timeout. Не аннотировать Feign interface `@RefreshScope`. Выбрать один простой подтверждённый механизм и объяснить в ADR. Не менять только значение gauge, оставляя старый timeout в HTTP клиенте.
- Полученную Git SHA/semantic revision и effective revision различать. Если Config Client не экспонирует SHA, показать SHA из реального Config Server response и связать semantic revision, не угадывать. SHA в diagnostics/logs, не высококардинальный metric label.
- Не пересоздавать Hikari, scheduler, локальный flag cache и другие stateful компоненты при refresh. Не вводить generic config framework. Логировать apply/reject/actual attempts без raw payload/secrets. Если ошибка происходит до scope event, диагностика отражает отсутствие нового apply/достоверную ошибку, а не выдуманный failure counter.

### 7.4. Live Demo и verification

`make case2-prepare`: healthy WireMock, baseline 4s/2 attempts, inventory обоих Pod, flag/другие кейсы в baseline. `make load CASE=2`: стабильный offered arrival rate. `make case2-fault`: WireMock fixed delay 6000ms. До изменения контролируемый запрос ожидает примерно 8.1s плюс overhead; после ~1s и одна попытка, всё ещё UNKNOWN. Это containment деградации, не восстановление провайдера. Circuit Breaker/Bulkhead остаются production-рекомендацией, не обязательным новым компонентом demo.

В IDE отредактировать **live config repo**: 4s→1s, 2→1, revision+1, commit/push. `make case2-change` делает только такой же diff/commit/push. Зафиксировать Git push и прежнюю policy обеих JVM до refresh. Затем отдельная `make case2-refresh` вызывает защищённый адресный Bus Refresh и наблюдает применение на двух исходных UID/JVM start/imageID. В Grafana Git push и Bus Refresh показываются разными annotations. `make case2-verify` проверяет HTTP timeout/attempts и journal. `case2-fault-off` снимает fault. `case2-rollback` возвращает baseline новым revision через commit/push и такой же явный refresh. `case2-invalid` проверяет LKG и valid recovery тем же механизмом. Отдельно проверить отложенный/повторный refresh и недоступность Config Server — running LKG и fail-fast нового required-import процесса. LKG в памяти не переживает restart.

## 8. Кейс 3 — Operational Feature Toggle и фоновые задачи

### 8.1. Бизнес-сценарий и реальная работа

Во время распродажи фоновые отчёты агрегируют продажи в той же PostgreSQL, что и пользовательские запросы оформления заказов. Фоновая агрегация временно откладываемая; критичные заказы продолжают приниматься. Цель — снизить конкуренцию за реальные ресурсы БД/пула, не останавливая всё приложение. Отчёты временно отстают, backlog сохраняется. Если конкуренция не наблюдается, не утверждать улучшение latency и не подменять её искусственной задержкой.

В каждом из двух Pod обычный `@Scheduled(fixedDelayString = "...")` job с не более чем одним активным batch на JVM. Стартовый интервал, batch size, timeout и pool size — статические lab defaults (например interval 500ms..5s, batch 200–1000, уточнить репетицией), не менять одновременно с флагом. Ограничить размер работы и доступные ресурсы. Реальная SQL агрегация по необработанным заказам, запись агрегатов и отметка processed. Выбор следующего batch и запись результата в одной ограниченной транзакции с `FOR UPDATE SKIP LOCKED` или эквивалентным доказуемым конкурентным claim. Обрабатывать разные заказы на двух Pod, не считать один заказ дважды. При ошибке транзакция откатывается, batch доступен для повторной обработки. Не держать транзакцию вокруг сетевого вызова, не добавлять внешнюю очередь, не использовать distributed lock без необходимости. Statement/transaction/connection acquire timeouts ограничивают зависание; подтвердить на выбранном драйвере/стеке.

```java
@Scheduled(fixedDelayString = "${demo.jobs.interval:500ms}")
public void execute() {
    if (!featureFlags.isEnabled("report-generation-enabled")) {
        return;
    }
    reportService.generateNextBatch();
}
```

Пример показывает ключевой путь; фактические имена и настройку синтаксиса `@Scheduled` проверить. `ReportService` — отдельный Spring bean с транзакционной границей, не self-invocation. Никаких собственных scheduler/framework. При выключении флага scheduler остаётся зарегистрированным. Уже начатая/допущенная по старому snapshot порция может завершиться. Не обещать мгновенную отмену, fencing или строгое распределённое запрещение старта в тот же момент. После подтверждённой сходимости и завершения in-flight batch новые batch не допускаются. При resume обрабатываем backlog с прежними ограничениями, не запускаем unbounded catch-up.

### 8.2. Минимальная система флагов

Одна строка `report-generation-enabled` в существующей business DB. `FeatureFlagRepository`/маленький SQL и `FeatureFlagService`; `FeatureFlagController` защищён операторским token. `PUT` атомарно меняет enabled и увеличивает revision при фактическом изменении значения, updated_at по DB clock; повтор того же значения идемпотентен по смыслу, возвращает текущее состояние. Конкурентные изменения имеют определённое DB ordering; не публиковать старую revision поверх новой. Не требуется отдельная таблица на каждый Pod или собственный сервер/SDK. В обычных запросах кода нет обращения к БД за флагом; admin API обращается к DB напрямую. Флаг не принадлежит GitOps/Config Server.

В каждой JVM stable singleton cache с immutable `FlagSnapshot` (enabled, revision, lastSuccessfulSyncTime) и атомарной заменой. Периодический bounded polling из PostgreSQL примерно раз в 3s (fixed delay, не в business request path), отдельный небольшой scheduler или подтверждённое отсутствие блокировки poll длинным job; не создавать thread pool на каждую проверку. Успешное чтение обновляет freshness даже без изменения revision; сбой не обновляет lastSuccessfulSyncTime и не затирает последнее значение. Cold start/unknown/нет успешной синхронизации — OFF. Для некритичных отчётов при устаревании кэша, например >15s (настраиваемый bounded lab default), effective enabled становится false, пока свежая синхронизация не восстановится. Не выдавать cached desired=true за effective=true при stale fail-safe. Зафиксировать monotonic revision, фактическую timestamp/age и причину effective OFF (disabled/uninitialized/stale). Не обещать, что запись флага возможна при полной недоступности общей DB; это компромисс простого решения, отдельный control plane в production — возможная альтернатива. Не реализовывать HA и UI ради одного boolean.

Проверки: обычный ON/OFF, повтор PUT, конкурентные записи, две реплики с локальными snapshot, stale cache и recovery, cold start safe default, отсутствие новых batch после OFF/convergence, завершение in-flight, сохранение backlog и безопасный resume. Доказать двойной Pod processing без двойного учёта (DB integration и E2E). Не изменять status/heap settings или вызывать Spring refresh в case3.

### 8.3. Нагрузка и демонстрация

`make case3-prepare` — flag ON, оба Pod подтверждают свежий effective ON, seed bounded backlog (ориентир десятки тысяч синтетических заказов, размер подбирается на репетиции и сохраняется в параметрах), проверить прогресс jobs. `make load CASE=3` — constant-arrival-rate POST orders через Service, при необходимости read-after-create в контролируемом smoke; не вводить искусственную latency в обработку заказа. Подобрать нагрузку так, чтобы при фоновой агрегации реально наблюдалась конкуренция (Hikari active/pending, acquire time, DB/SQL duration, CPU/IO при доступности, p95). Использовать реальные bounded SQL агрегаты, не добавлять `pg_sleep`, необоснованные блокировки пользовательских записей, unbounded query/heap load или фиктивные метрики для красивого графика. Не менять offered load, pool size, DB limits, batch size, mock delays в момент выключения флага. Не проводить case3 при исчерпанном backlog или без активных batches; проверять baseline. Если калибровка нужна, выполнить до демонстрации и документировать нагрузочный профиль.

Ручной путь: через локальный port-forward вызвать `PUT /internal/admin/flags/report-generation-enabled` с `{"enabled":false}` и операторским token; показать реальное persisted значение/ревизию и локальные effective values. `make case3-disable` использует **тот же API**. Проверить обе JVM, отсутствие новых batch после convergence (учесть races на границе), завершение активных batches и сохранение pending backlog. Grafana показывает фоновый throughput, customer p95/RPS/success, pool/DB contention, effective flag, age и uptime. После подтверждённой остановки `make case3-enable` или ручной PUT true; работа возобновляется с теми же limits, backlog не теряется. В цикле ON→OFF→ON измерить реальный эффект и сравнить сопоставимые окна; не считать 201 без committed order успехом. Учитывать k6 dropped iterations и offered vs achieved rate. Если нет улучшения customer latency, механизм pause всё равно может быть функционально корректен, но демонстрация resource contention считается недостаточно наглядной: откалибровать профиль или явно отметить ограничение перед митапом.

`make case3-verify ENABLED=false|true` проверяет persisted и effective флаг на expected Pod set, sync freshness, actual started/in-flight counters и DB evidence после bounded wait; проверяет новые orders, те же UID/JVM start/imageID и отсутствие refresh. Для ON доказать работу/прогресс при непустом backlog, для OFF — отсутствие новых batch после drain. `make case3-rollback` возвращает ON и healthy progress; `make reset` останавливает нагрузку, восстанавливает baseline и не стирает данные/артефакты. Подготовка следующего прогона создаёт новый RUN_ID и при необходимости seed backlog. Если DB failure injection проводится в отдельном тесте, не применять её во время главной интерактивной демонстрации.

## 9. Дополнительный кейс 4 — Kubernetes ConfigMap Hot Reload

Рабочая отдельная альтернатива Config Server. Устанавливается опционально `make watcher-enable` либо `make bootstrap WATCHER=1`, не требуется для трёх основных кейсов. Тот же business image, один Deployment, overlay `watcher-only`. `make case4-prepare` переключает overlay декларативно, ожидает Ready; переход сам может вызвать rollout, фиксируется отдельно и не входит в измерение hot reload. Config Client/Bus отключены; доказать отсутствие запросов к ним при старте/refresh (в т.ч. при недоступности). Spring Cloud Kubernetes читает runtime ConfigMap через Kubernetes API (`kubernetes:` import/starter/labels/annotations сверить с выбранной версией). Watcher официальный, обнаруживает изменения и инициирует HTTP refresh **каждой** обнаруженной реплики, не один случайный Service request. Минимальный RBAC scoped namespace, только нужные ресурсы, не cluster-admin. Management refresh доступен только доверенному watcher; если выбранная stock реализация не поддерживает auth, изолировать внутренний endpoint в пределах lab и явно описать ограничение, не обещать несуществующую сетевую защиту.

Стабильный runtime ConfigMap `demo-runtime-report`, без hash suffix или checksum в Pod template (отдельно от startup ConfigMap кейса 1):

```yaml
data:
  application.yml: |
    demo:
      report:
        revision: 1
        max-page-size: 500
```

Git commit уменьшает max-page-size **500 → 100**, увеличивает revision. Validated immutable report snapshot (1..1000). `GET /api/demo/reports?limit=1000` действительно возвращает соответственно 500/100 записей (детерминированные реальные report rows или простые синтетические rows; явно документировать, не выдавать за измерение DB performance). Уменьшение страницы не гарантирует меньшую суммарную нагрузку. Argo sync только ConfigMap, Watcher refresh, оба UID/start time/imageID остаются прежними после подготовки. Проверить invalid candidate, rollback новым commit со значением 500 и новой revision. `make reset` возвращает prod overlay и baseline. Case4 dashboard provisioned с core dashboards, допускается No data когда watcher mode неактивен; не считать его нулём/успехом.

Дополнительный **необязательный** парный эксперимент: одну и ту же `StatusPolicy` применить из ConfigMap и Config Server на одинаковой нагрузке, если это можно сделать без усложнения основного проекта. Не добавлять его в обязательный scope и не сравнивать скорости как benchmark без такого эксперимента. В выступлении честно объяснить пересечение возможностей Config Server и Watcher.

## 10. Инфраструктура и безопасный bootstrap

Локальный kind cluster `config-lab`, один control-plane или control-plane + worker в зависимости от ресурсов. Namespaces `demo`, `platform`, `monitoring`, `argocd`. Предварительная оценка 8 vCPU / 12–16 GiB RAM для Docker, не гарантированное требование: выполнить preflight и документировать реальные ресурсы. Low-load profile обязателен. Requests/limits для всех компонентов, запас на surge, ограниченная retention Prometheus (например 24h). PostgreSQL сохраняет данные в пределах жизненного цикла стенда. Не обещать HA/production security. ARM64 совместимость образов проверять, не предполагать. Не менять чужие кластеры, kubecontext, Docker settings без согласования.

Bootstrap в обычном режиме:

1. Проверить Docker/kind/kubectl/Helm/Git/Java/Make, доступ к registries, свободные порты, ресурсы. Создать `.lab/` (gitignored), собрать business/config-server images, загрузить в kind. Уникальный local image tag и `IfNotPresent`/`Never`; `ENTRYPOINT` exec form, SIGTERM получает JVM, non-root и writable temp dirs где поддерживается.
2. Создать именованный кластер и namespaces. Сгенерировать credentials PostgreSQL, RabbitMQ и operator API вне Git/логов. Установить pinned PostgreSQL, RabbitMQ, WireMock. Gitea не устанавливается. Прежние данные при миграции сохраняются.
3. Проверить GitHub repos Sheventon/production-config-gitops и Sheventon/production-config-properties, HTTPS Git из Docker/kind и host push credentials. Заполнить пустые repo seed commits, сохранить существующую историю. Live clones .lab/repos/gitops-demo и .lab/repos/config-demo имеют GitHub HTTPS origins. Публичное чтение без токенов, write token остаётся только на host.
4. Установить Config Server, проверить GET /production-config-demo/prod/main и защиту локального targeted Bus Refresh. Установить Argo CD с GitHub Application. Argo синхронизирует один business Deployment с двумя Ready. Проверить concurrent Liquibase startup. Webhook не требуется.
5. Установить Prometheus, kube-state-metrics, Alertmanager, Grafana, provision datasource и dashboards из файлов. Spring Boot Admin и Watcher не нужны для core bootstrap. Watcher установить только явно по дополнительной команде/профилю.
6. Smoke: 2 Pod Ready, same imageID, DB order insert/read, реальные status GET, flag ON/fresh, наличие baseline job progress при seed, scrape targets, Grafana dashboards, Argo sync, effective policy. Выдать localhost URLs, username и безопасный способ получить credentials.

Bootstrap максимально идемпотентен, ошибки имеют понятные messages и bounded timeout. Все необходимые порты и способы работы с двумя live Git repos документированы. `make ports` управляет PID-файлами port-forward, bind localhost, не создаёт дубликаты. `make teardown CONFIRM=...` удаляет только именованный lab cluster и относящиеся к нему процессы; явное подтверждение, не удалять чужие data/volumes/repositories. Секреты в Kubernetes Secrets, права минимальны; base64 не является encryption at rest. Public ingress не требуется. Приватные management endpoints, только необходимая actuator exposure, безопасное логирование. Не утверждать, что NetworkPolicy работает на default kind CNI без подтверждения; production TLS, RBAC, encryption at rest, secret rotation, HA и backup описать в limitations.

### 10.1. Probes и graceful shutdown

Проверки на основном HTTP порту 8080 (либо Actuator additional paths `/livez`, `/readyz` на основном порту при отдельном management port). Start values:

```yaml
startupProbe:
  httpGet: {path: /actuator/health/liveness, port: 8080}
  periodSeconds: 5
  failureThreshold: 30
livenessProbe:
  httpGet: {path: /actuator/health/liveness, port: 8080}
  periodSeconds: 10
  timeoutSeconds: 2
  failureThreshold: 3
readinessProbe:
  httpGet: {path: /actuator/health/readiness, port: 8080}
  periodSeconds: 5
  timeoutSeconds: 2
  failureThreshold: 2
```

`server.shutdown=graceful`, `spring.lifecycle.timeout-per-shutdown-phase=30s`, `terminationGracePeriodSeconds: 60` как стартовый бюджет, проверить суммарные фазы, включая bounded jobs и executors. Не запускать новые batch при shutdown, корректно завершать/откатывать начатые. При необходимости небольшой обоснованный preStop с учётом grace period. Никакого liveness restart из-за WireMock/DB/Config Server/RabbitMQ. Readiness подтверждает запуск и обязательный initial config; не привязывать её к отказу внешнего провайдера или флага, который не мешает основной работе. Поведение при общей DB outage отдельно описать, не устраивать readiness/liveness каскад. Не обещать, что endpoint removal мгновенен.

## 11. Нагрузка k6 и сравнимость результатов

Реальный k6, pinned image, Kubernetes Job в lab namespace через Service DNS, не port-forward на один Pod. Предусмотреть `BASE_URL`, `RATE`, `DURATION`, `PRE_ALLOCATED_VUS`, `MAX_VUS`, `RUN_ID`, request timeout, seed. Основной executor `constant-arrival-rate`, фиксированный offered rate до/во время/после изменения. Достаточно VU для latency case2; не скрывать dropped iterations, достигнутый RPS и HTTP/network errors. Проверить наличие реального трафика на обеих репликах. Не ретраить запросы скрыто со стороны k6. Checks: contract/status/body, created orders, actual result/attempts/report limit, expected faults отделить от технических failures. В case2 `202 UNKNOWN` не равно бизнес-успеху. В case3 success — фактический committed order. Case-specific thresholds: не выдавать запланированную деградацию за нарушение штатного SLO и не скрывать exit code. `make load-stop` завершает только lab load. Не запускать параллельно две нагрузки по умолчанию.

| Case | Traffic | Стартовый профиль для репетиции | Результаты |
|---|---|---|---|
| 1 | GET work?durationMs=100 | 20 iter/s, 4–6m | rollout availability/errors, heap, latency |
| 2 | GET payment-status | 8 iter/s, 5–7m, VU ≥ примерно 100, client timeout > operation budget | p95/p99, attempts, KNOWN/UNKNOWN, in-flight |
| 3 | POST orders | 15–40 iter/s, 5–7m; seed backlog и batch limits откалибровать до прогона | order success/latency, real DB contention, backlog, background progress |
| 4 (extra) | GET reports?limit=1000 | 5 iter/s, 2–3m | actual limit, revision, HTTP errors |

Это начальные настройки, не проверенный benchmark. Сохранить выбранные параметры, ресурсы, offered/achieved rate, dropped iterations, stdout, machine-readable summary (доступное копирование до удаления Job или volume). Для case3 сравнить ON/OFF/ON при сопоставимых windows и данных, не менять интенсивность нагрузки или ресурсы в момент toggle. Нужны отдельные реальные измерения order latency и фоновой нагрузки; если нет наблюдаемого contention, честно фиксировать и калибровать bounded профиль. Не использовать произвольный `sleep` в order path, фиктивный metric или заранее заданный график. Для кейса 1 не требуется доводить JVM до OOM. Собирать `artifacts/<run-id>/`, не подменять реальные результаты.

## 12. Наблюдаемость и Grafana для большого экрана

### 12.1. Метрики

Actuator + Micrometer Prometheus registry, реальные HTTP histogram buckets и JVM/process/Tomcat metrics. Prometheus per-Pod scrape через PodMonitor/ServiceMonitor или Kubernetes SD + relabel; namespace/pod labels стабильны. Interval 2–5s для lab (проверить ресурсы). kube-state-metrics для replica/Pod identity; реальные Config Server/RabbitMQ health/scrape. Реальные application metrics; имена ниже — контракт экспортируемых Prometheus имён, разрешена синхронная коррекция с dashboards/tests/docs. Использовать единицы seconds/bytes и `_total` только для counter, histogram `_bucket/_sum/_count`. Не агрегировать p95 как average p95 реплик. Не использовать high-cardinality labels user/order/externalId/Git SHA/raw URLs. SHA и UID в state/evidence (KSM штатный UID допустим). Missing data не превращать в «0, успех»; duplicate series и исчезнувшие pods учитывать. Инициализировать bounded counters где уместно. Gauges со strong reference.

| Метрика | Семантика / bounded labels |
|---|---|
| `http_server_requests_seconds_{bucket,sum,count}` | actual HTTP, uri template, method, status |
| `process_start_time_seconds`, `process_uptime_seconds` | continuity per Pod |
| `demo_jvm_max_heap_bytes`, `jvm_memory_used_bytes` | `Runtime.maxMemory()`; heap usage (area=heap) |
| `jvm_gc_pause_seconds_{count,sum,bucket}` | actual GC pauses; проверить регистрацию |
| `tomcat_threads_busy_threads`, `tomcat_threads_current_threads` | actual threads, включить MBean registry если нужен |
| `demo_status_requests_total` | outcome=KNOWN/UNKNOWN |
| `demo_status_request_duration_seconds_{bucket,sum,count}` | full operation including retry, outcome |
| `demo_status_attempts_total` | actual outbound calls, outcome=SUCCESS/TIMEOUT/ERROR |
| `demo_status_inflight` | in-flight operations |
| `demo_config_effective_revision`, `demo_config_refresh_generation`, `demo_config_last_apply_timestamp_seconds` | effective snapshot, source=config_server/configmap |
| `demo_config_apply_total` | source, outcome=SUCCESS/REJECTED; actual apply attempt |
| `demo_status_read_timeout_seconds`, `demo_status_max_attempts` | real effective policy |
| `demo_orders_committed_total`, `demo_order_duration_seconds_{bucket,sum,count}` | committed orders / actual end-to-end service duration, optional bounded outcome |
| `demo_report_batches_started_total`, `demo_report_batches_completed_total` | actual admitted/finished nonempty or attempted batches; clearly define empty vs nonempty and outcome |
| `demo_report_batches_inflight`, `demo_report_rows_processed_total` | real in-flight / committed processed rows (counter after commit) |
| `demo_report_jobs_skipped_total` | skipped scheduler tick due to effective OFF, reason=disabled/stale/uninitialized |
| `demo_report_backlog` | observed count of pending orders, periodically queried with bounded cost, not fake; across Pods use latest/max not sum |
| `demo_flag_effective_enabled`, `demo_flag_cached_revision`, `demo_flag_last_sync_timestamp_seconds` | effective 0/1, cache rev and real last successful DB read; unset/0 timestamp treated explicitly |
| `demo_flag_sync_total` | outcome=SUCCESS/ERROR; no timestamp refresh on failure |
| `hikaricp_connections_active`, `hikaricp_connections_pending`, `hikaricp_connections_max`, `hikaricp_connections_acquire_seconds_*` | actual pool usage/wait; verify actual metric names |
| `demo_report_batch_duration_seconds_*`, optional `demo_db_operation_duration_seconds_*` | real measured transaction/SQL duration, not artificial sleep |
| `demo_report_max_page_size` | effective watcher report limit |
| `kube_deployment_status_replicas_available`, `kube_pod_container_status_restarts_total`, `kube_pod_created`, `kube_pod_info` | KSM, rollout/identity/readiness |

Additional Postgres exporter/DB CPU/IO metrics optional when real and inexpensive; must not depend on unavailable metrics to show case3. At least actual pool usage/acquire or actual DB operation duration to support observed contention. Document precise metric definitions and PromQL in `docs/metrics.md`. Batch counters must reflect real semantics (avoid counting empty ticks as processed batches); `afterCommit` or equivalent for processed/created. Dashboard may use actual k6 summary separately; k6 remote write optional if configured correctly. No synthetic success indicators.

### 12.2. Automatically provisioned dashboards

Four core dashboards and one extra watcher dashboard, JSON as code with stable UIDs, datasource UID `prometheus`, folder `Production Configuration Lab`, default last 15 min, refresh 2–5s (calibrate), variables namespace/pod, browser timezone. Grafana accessible immediately after `make bootstrap`, no manual dashboard import, datasource configuration or editing JSON before demo. For each core case first viewport at 1920x1080 in browser kiosk/full-screen: 2–4 large KPI stat panels and 2–3 large, directly relevant time-series plots, simple titles, readable legends, units and line colors with distinguishable per-Pod series. No mandatory scrolling to see central result; extra diagnostics in collapsible rows below. Separate axes/panels for incomparable units (do not plot latency seconds and throughput on unlabelled common scale). Explicit separate annotations for Git push and Bus Refresh, plus fault/flag OFF/ON/rollback, local API token scoped; for manual route a mark command/API uses actual time, record uncertainty, no invented events. If annotation API temporarily unavailable, timeline JSON retained and error reported. Show `No data`/stale as such. Core dashboards work even with watcher uninstalled. Extra dashboard may show inactive/no data in prod; clear text.

| UID / title | First viewport (central question) | Diagnostic panels below |
|---|---|---|
| `lab-overview` / 00 — Overview | Ready Pods, RPS, HTTP errors, heap, time-series latency and replicas | Effective revisions, flag/age, status outcomes, target up, workload health |
| `lab-gitops` / 01 — GitOps & Rolling Update | heap per Pod (256→512 MiB), Ready replicas, JVM age; heap timeline, replicas/availability and HTTP errors | Pod replacement/UID evidence, imageID via actual inventory (if not metric, link/label honestly), GC pause, RPS, p95, restarts, Argo sync/health in UI or real metrics |
| `lab-config` / 02 — Config Server & Bus | effective timeout, attempts, revision per Pod; status latency p95 timeline, actual attempts/request, KNOWN vs UNKNOWN | In-flight, busy threads, last apply/reject, uptime/start, scrape availability, Config Server/RabbitMQ actual health |
| `lab-flags` / 03 — Feature Toggles & Background Jobs | effective flag per Pod, active batches, order success; order p95, actual background batches/rows processed, real pool/DB contention | persisted rev from diagnostic or actual metric, cache age, skipped ticks, backlog, errors, RPS, dropped iterations evidence, JVM start and convergence |
| `lab-watcher` / 04 — ConfigMap Hot Reload (extra) | effective limit/revision per Pod, JVM uptime; returned rows and effective limit timeline | rejected applies, availability, mode, actual report request counts |

If a stat such as “2/2 updated” is shown, compute from real expected/current replica set and fresh effective data or use explicit verification evidence, never hardcode. Query for case3 pool/p95 and batches separately. Show healthy status call vs 202 explicitly, not green for all 2xx as business recovery. Dashboard screenshot review required: open actual dashboard with sample traffic on representative 1920x1080 viewport, ensure legibility; save real screenshot where available. `CODE_MAP.md` links UIDs and points to actual instrumentation. Validate `/actuator/prometheus`, Prometheus API, Grafana dashboard API and rendered charts, no stale/empty successful series. Provision Alertmanager and one meaningful lab alert (e.g. target down or stale config/flag sync) with real firing/recovery; optional extra rules; keep alerts out of main talk. Spring Boot Admin optional registers individual Pods if used, no business dependency.

## 13. Команды, ручной режим и evidence

Все targets через настоящий механизм, не заменяют изучаемое изменение. Имена параметров below — контракт, document equivalents if needed.

```bash
make preflight
make bootstrap
make verify
make ports
make case1-prepare
make load CASE=1 RATE=20 DURATION=5m
make case1-change
make case1-verify
make case1-rollback
make load-stop
make case2-prepare
make load CASE=2 RATE=8 DURATION=6m
make case2-fault
make case2-change
make case2-refresh
make case2-verify
make case2-fault-off
make case2-rollback
make case2-invalid            # отдельная проверка + обязательное восстановление
make load-stop
make case3-prepare
make load CASE=3 RATE=20 DURATION=6m
make case3-disable
make case3-verify ENABLED=false
make case3-enable
make case3-verify ENABLED=true
make case3-rollback
make load-stop
make e2e                     # три основных кейса, low-load, включая rollback/reset
make reset
# Дополнительный кейс (не влияет на основной e2e):
make watcher-enable
make case4-prepare
make load CASE=4 RATE=5 DURATION=3m
make case4-change
make case4-verify
make case4-rollback
make load-stop
make reset
make e2e-extra               # optional watcher mode, полный дополнительный прогон
make teardown CONFIRM=config-lab
```

`make bootstrap WATCHER=1` допустимый альтернативный способ установки watcher. Case-specific actions fail nonzero при отсутствии prerequisite/timeout. `make load` стартует Job, возвращает управление после bounded readiness/startup, нагрузка продолжается; wait/stop отдельны. Scripts `set -euo pipefail`, явный lab context `kind-config-lab`, bounded polling/retry, проверяемый exit status, без глобальных изменений и unbounded waits. `make reset` останавливает lab k6, возвращает prod overlay/heap/status policy/healthy WireMock/flag ON, проверяет Ready и effective baseline, не стирает заказы/агрегаты/backlog/артефакты и не откатывает монотонную revision назад. Дополнительный reset seed backlog при подготовке case3, не в процессе сравнения. Не трогать чужие репозитории/кластеры.

### 13.1. Интерактивный маршрут обязателен

Автоматизация готовит стенд и собирает результаты, но публичный показ не должен сводиться к запуску непрозрачных скриптов.

- GitOps: IDE → `.lab/repos/gitops-demo` → фактические startup CM/limit YAML → обычные `git diff`, commit, push → Argo UI → Grafana → verify. Не показывать только seed file. 
- Config Server: IDE → `.lab/repos/config-demo/production-config-demo-prod.yml` → revision/timeout/attempts diff → commit/push → отдельный case2-mark → case2-refresh → RabbitMQ/Bus → Grafana → verify. Отдельно открыть Config Server main/YAML, client YAML, реальный snapshot code.
- Feature Toggles: показать actual `@Scheduled` method/flag cache/SQL, через локальный HTTP client (`curl` или IDE HTTP request file без токена в Git) выполнить авторизованный PUT → GET authoritative value → Grafana → verify OFF/ON. Admin UI не нужен; подготовить короткий `.http` example с env placeholder или безопасную команду. Не открывать raw credentials и не публиковать секрет на экране.

Для ручного пути provide `make observe CASE=N` / `make mark CASE=N EVENT=...` или столь же простые команды; observer до действия захватывает expected set и timeline, после push/API ack фиксирует T0, записывает annotation и bounded observation. Автоматический caseN-change/disable/enable использует те же YAML/API; в README exact manual commands and how to observe. Ручной показ должен работать после обычного bootstrap без скрытой prerequisite, rebuild или дополнительных charts. CASE 1 rollout — ожидаемое изменение только Pod; между кейсами сохраняется image. Кейс 4 mode switch отдельный и измеряется отдельно.

### 13.2. Evidence и timestamps

До action получить expected Pods (2), inventory UID/name, imageID, start time, effective settings через per-Pod diagnostics (port-forward/exec/API proxy, не один Service response). T0 = ack remote commit/DB API mutation; T1 = observed event/resource, если доступен; T2 = first observed effective change; T3 = all expected replicas apply. Для case1 T3 — два новых Ready Pod с actual heap; case2/3/4 expected UID set неизменен. Потерянный/пересозданный Pod в no-restart interval — fail/inconclusive, не уменьшать expected set. Poll 0.5–2s, UTC observation bounds; для manual marker записать возможный lag. Case3 дополнительно T4 = drain complete, после T3/T4 assert no new admitted batches, measure resume; не путать cached rev с effective flag. Сохранить `artifacts/<run-id>/caseN/{before.json,after.json,timeline.json,verification.json,k6-summary.json,logs/}` (or documented equivalent), actual Git SHA, flags rev, outcome/metrics/window. Графики и скриншоты только из выполненных прогонов. `docs/results.md`: дата, hardware, versions, load profile, actual observations, caveats. Не обещать производительность production на основе одного kind run.

Целевые ориентиры local propagation: rollout ≤120s при достаточных ресурсах; Config refresh ≤15s; flag convergence ≤15s при 3s polling, drain отдельно; Watcher ≤30s. Это измеряемые lab goals, не SLA: при нарушении выявить причину, не увеличивать таймауты/ослаблять acceptance молча. Functional success и timing success различать. Если Docker/network/tooling/resource blocker — предоставить фактический partial implementation, точную команду и статус BLOCKED, не выдавать за готовность.

## 14. Тестирование и review

| Тип | Проверки |
|---|---|
| Unit | validation, retry semantics, snapshot capture, UNKNOWN mapping, flag unknown/stale/default/age/monotonic revision, no batch when OFF, report cap, order input, bounded workload |
| Spring context | actual proxy identity/target recreation, event ordering, invalid LKG, no unwanted refresh of scheduler/cache, startup mode and precedence, management/admin security, health probes |
| Integration | PostgreSQL Testcontainers + Liquibase; committed order CRUD; concurrent claim/aggregate/mark across independent transactions, rollback/no double count, backlog preserved; flag atomic revision and DB sync errors/recovery; WireMock real delays, actual Feign Options and attempts; Config Server real Git + Bus RabbitMQ event targeting; watcher binding where applicable |
| Kubernetes E2E core | actual GitHub commit→Argo rollout; local authorized Bus Refresh→Bus→both existing Pods; actual flag API→polling→OFF/drain→ON, real orders/backlog; image/UID/JVM continuity, load, rollback/reset |
| Kubernetes E2E extra | watcher-only startup without Config Server/Bus, stable ConfigMap→Watcher→both, 500→100 rows, invalid/rollback, no restart during change |
| Infra validation | Helm template, Kustomize both overlays, manifest validation, pinned artifact resolution, promtool config/rules, Grafana JSON/API/render, actual scrape/alerts |
| Load and demo | k6 smoke + core and extra scripts, actual summaries, comparable windows, no dropped load concealed; interactive rehearsal core in order; repeat after reset |

`./gradlew clean test`, separate `integrationTest` (document Docker requirement), `make verify`, `make e2e`, `make e2e-extra`. Faster bounded timeout in tests allowed if true transport behavior exercised. Bounded polling/Awaitility, not arbitrary sleeps as only assertion. Use regression tests for fixed defects; do not suppress tests. Check code for unnecessarily complex classes, hidden semantics, readability of actual YAML and UI paths. No formal LOC cap; human review of key files + CODE_MAP. No fake example files just to pass review.

## 15. Критерии приёмки (AC-01..AC-32)

Статусы `PASS / FAIL / BLOCKED / NOT RUN`. Каждый AC связан с командой/методом и evidence path в `docs/ACCEPTANCE_CRITERIA.md`. PASS только при реально выполненной required verification. Для core readiness обязательны все критерии, кроме AC-17 (extra); AC-18/20/21/23/25/28 в core оцениваются по core subset, отдельный extra evidence при включении. Для полного deliverable также AC-17 и extra части обязательны. Не блокировать три основных кейса отсутствием установленного optional Watcher; не выдавать незавершённый extra за PASS полной версии.

| ID | Проверяемый результат |
|---|---|
| AC-01 | Один business JAR/image, один активный Deployment, две реплики; Java 25, records DTO/snapshots, no Lombok, Wrapper, pinned versions и фактический startup/build. |
| AC-02 | Чистый `make bootstrap` создаёт core lab без ручного импорта/установок; prerequisites, generated secrets, bounded waits. |
| AC-03 | Два реальных GitHub repo пользователя, live clones, Argo и Config Server читают свой source; changes через authoritative owner. |
| AC-04 | 2 Ready Pod, probes, реальный WireMock/DB, order/status smoke и Actuator scrape. |
| AC-05 | GitOps commit меняет heap 256→512 MiB, limit 512Mi→1Gi, automatic rollout; оба UID новые, тот же фактический imageID, effective heap/limit изменились. |
| AC-06 | Непрерывная k6 нагрузка и evidence readiness/shutdown/errors/latency/dropped iterations при rollout; low-load goal 0 rollout-induced errors, нарушения исследованы. |
| AC-07 | Git rollback baseline и обе Ready реплики. |
| AC-08 | Baseline status 4s/2 attempts, реальный WireMock 6s fault, UNKNOWN/202, никаких списаний. |
| AC-09 | GitHub commit/push отдельно от защищённого локального POST busrefresh/production-config-demo:**→RabbitMQ/Bus→оба client; effective 1s/1 attempt с новой revision, те же Pod UID/JVM start. |
| AC-10 | Actual HTTP latency и attempts изменились (controlled probe ~8.1s→~1s с overhead), журнал mock подтверждает, under-load p95/in-flight/UNKNOWN measured. |
| AC-11 | Invalid candidate отклонён, LKG сохранён, failure видим, valid commit восстанавливает; in-flight использует один snapshot. |
| AC-12 | Config Server unavailable/пропущенный Bus event: поведение startup vs running, targeted recovery, no liveness restart storm; rollback valid revision. |
| AC-13 | Реальная `feature_flags` в business PostgreSQL, защищённый API, монотонная revision, идемпотентное повторное PUT, per-JVM polling/cache, cold start/stale OFF и recovery доказаны. |
| AC-14 | Фоновая SQL-агрегация реально обрабатывает заказы обеими JVM, атомарный claim/aggregate/mark; конкурентные tests, no double count, no lost backlog. |
| AC-15 | При OFF обе effective replicas false, admitted work drains, после bounded convergence/drain новых batch нет, заказы продолжают создаваться; same UID/JVM/image, no Spring refresh; ON возобновляет bounded progress. |
| AC-16 | ON/OFF/ON under same offered load: реальная contention/throughput/backlog/order latency/success evidence, documented calibration; отсутствие измеримого эффекта явно считается недостаточной наглядностью для данного demo, не скрывается. |
| AC-17 | Extra: watcher-only same image, Config Client/Bus disabled, stable CM GitOps→Watcher refresh, actual 500→100 rows on both, unchanged UID/start in interval, invalid/rollback, reset to prod. |
| AC-18 | 4 core dashboards + extra provisioned JSON/datasource; real samples, actual metrics/identity, time-series, no fabricated series, extra inactive state clearly shown. |
| AC-19 | Prometheus per-Pod, KSM, valid rules и реальное alert firing/recovery, bounded labels. |
| AC-20 | Core 3 k6 scripts + smoke; extra script available, executed with extra; parameterized fixed arrival rate, both Pods receive traffic, saved real summaries/dropped iterations. |
| AC-21 | Все применимые actions/verify/rollback bounded and context-safe; nonzero on failure, real T0/T2/T3, case3 drain T4; manual markers/evidence. |
| AC-22 | README: startup, URLs, credentials retrieval, resources/versions, exact run/stop/reset/teardown; runbook 30–40 min, contingency with real fallback evidence. |
| AC-23 | Required unit/context/integration/E2E/infra/dashboard checks реально запущены, evidence; любые blockers отдельно. |
| AC-24 | Lab-only context, localhost, authorized mutation/management paths, least privilege, no exposed secrets, documented production limitations. |
| AC-25 | Repeat after reset без rebuild/hand installation; baseline restored, evidence/data retained. |
| AC-26 | Все три core cases последовательно запускаются на одном заранее поднятом prod stand, один business Deployment. |
| AC-27 | Ручной IDE Git edit→commit→push для 1/2 и ручной authorized PUT для 3 работают тем же механизмом, что automated scripts; verify наблюдает реальные outcomes. |
| AC-28 | `docs/CODE_MAP.md` содержит фактические пути/символы, ключевые 3–7 файлов на core case, live clone paths, dashboard UIDs и команды, проверен против репозитория; extra отдельный. |
| AC-29 | Human code review: ключевой путь каждого кейса объясним Junior, минимальные justified abstractions, readable actual Argo/Kustomize/Spring YAML, отсутствуют fake demo duplicates; correctness preserved. |
| AC-30 | Core Grafana presentation view на 1920x1080: большие KPI и 2–3 основных plots видны без прокрутки, readable titles/units/legends, actual change annotations; проверены живые панели. |
| AC-31 | Между core кейсами нет rebuild, chart installation, mode/profile switch; imageID unchanged, замена Pod только предусмотренная GitOps/rollback. |
| AC-32 | Реальная интерактивная репетиция всех трёх core кейсов в порядке митапа с нагрузкой, code walkthrough, Grafana, manual actions, rollback/reset и измеренными результатами; полный отчет, no fake demo success. |

## 16. Документация и runbook

В `docs/demo-runbook.md` короткий сценарий на 30–40 мин: заранее `make bootstrap/verify/ports`, три основных кейса, реальные files/commands, expected vs observed, fallback and reset. Пример распределения: GitOps 7–8 мин, Config Server/Bus 10–12 мин, Feature Toggles 9–10 мин, сравнение/extra Watcher/Q&A 5–8 мин. Это инженерный runbook, не замена тексту доклада. Не устанавливать charts и не собирать образ в live part. Case4 — запись собственного проверенного прогона или отдельный показ, не нарушающий core session. Сохранить fallback реальные screenshots/logs/recording при возможности, иначе actual evidence JSON + описать limitation. Не придумывать записи.

README — короткий quickstart; CODE_MAP — навигация, реальные пути; architecture/ADR — только существенные решения; versions — проверенные матрицы; metrics — definitions/queries; results — measured values and limitations; troubleshooting — failure/recovery. Держать docs согласованными с кодом. Матрица AC и progress актуализируются на каждом этапе.

## 17. Порядок реализации и Definition of Done

Работать по `docs/CODEX_PROMPTS_RU.md` v3.0; архитектура и матрица AC до реализации. Этапы: 00 анализ; 01 versions/skeleton; 02 baseline app/DB/WireMock; 03 core infra; 04 GitOps; 05 Config Server/Bus; 05R refresh review; 06 operational flags and real jobs; 06R jobs/flags review; 07 extra Watcher; 08 monitoring; 09 k6/commands/evidence; 10 rehearsal/manual/code map; 11 independent review; 12 remediation/final verification. Дополнительный 07 можно перенести после core integration, только по согласованию, не удаляя из полного scope. Metrics/tests и минимальные case scripts создаются сразу в каждом этапе, а не откладываются до 08–09. Каждый этап завершает фактическая проверка, review и обновление progress/AC. Не переходить автоматически к следующему. Согласовать существенные изменения требований и версий.

Готовность к митапу означает, что три core кейса можно показать в реальном времени на одном стенде, реальный код понятен, реальные dashboards готовы, manual and automated paths проверены. Готовность всей поставки также требует отдельно проверенного дополнительного кейса. Отчёт о readiness опирается на AC, не на количество написанных файлов. Если окружение Codex не позволяет выполнить часть проверок, сохранить реализацию и команды, отметить BLOCKED, не выдавать её за полностью проверенную.

## 18. Первичная документация (проверять на закреплённых версиях)

- [OpenGitOps](https://opengitops.dev/), [Argo CD automated sync](https://argo-cd.readthedocs.io/en/stable/user-guide/auto_sync/), [health](https://argo-cd.readthedocs.io/en/stable/operator-manual/health/)
- [Kubernetes ConfigMap](https://kubernetes.io/docs/concepts/configuration/configmap/), [Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/), [probes](https://kubernetes.io/docs/concepts/workloads/pods/probes/), [Pod lifecycle](https://kubernetes.io/docs/concepts/workloads/pods/pod-lifecycle/)
- [Gradle Java compatibility](https://docs.gradle.org/current/userguide/compatibility.html), [Spring Cloud supported versions](https://github.com/spring-cloud/spring-cloud-release/wiki/Supported-Versions), [Spring Boot](https://spring.io/projects/spring-boot)
- [Config Server Git backend](https://docs.spring.io/spring-cloud-config/reference/server/environment-repository/git-backend.html), [Config Client](https://docs.spring.io/spring-cloud-config/reference/client.html), [Bus endpoints](https://docs.spring.io/spring-cloud-bus/reference/spring-cloud-bus/bus-endpoints.html), [Bus addressing](https://docs.spring.io/spring-cloud-bus/reference/spring-cloud-bus/addressing.html)
- [RefreshScope](https://docs.spring.io/spring-cloud-commons/reference/spring-cloud-commons/application-context-services.html), [OpenFeign](https://docs.spring.io/spring-cloud-openfeign/reference/), [Kubernetes Configuration Watcher](https://docs.spring.io/spring-cloud-kubernetes/reference/spring-cloud-kubernetes-configuration-watcher.html), [Spring Boot Graceful Shutdown](https://docs.spring.io/spring-boot/reference/web/graceful-shutdown.html)
- [PostgreSQL SELECT / SKIP LOCKED](https://www.postgresql.org/docs/current/sql-select.html), [transaction isolation](https://www.postgresql.org/docs/current/transaction-iso.html), [WireMock stubbing](https://wiremock.org/docs/stubbing/)
- [Grafana provisioning](https://grafana.com/docs/grafana/latest/administration/provisioning/), [Prometheus query functions](https://prometheus.io/docs/prometheus/latest/querying/functions/), [k6 constant arrival rate](https://grafana.com/docs/k6/latest/using-k6/scenarios/executors/constant-arrival-rate/)

## GitHub startup timeout · уточнение 2 декабря 2026

Получение конфигурации — startup/infra setting GitOps. Prod ConfigMap задаёт `SPRING_CLOUD_CONFIG_REQUEST_READ_TIMEOUT=15000`, стандартный Spring env priority перекрывает fallback `request-read-timeout: 5000` в client YAML. Это время чтения Config Server, не `demo.status-policy.read-timeout` downstream API. Последний по-прежнему принадлежит только Config repo. Git backend connection timeout 10 с, Config Client connect timeout 1500 мс. Значения ограничены, required import и fail-fast сохраняются. Первый GitHub rollout выявил реальные startup read timeouts на 5 с, это основание изменения. Более длинный startup timeout не гарантирует доступность GitHub. Образ для этой правки не перестраивается, меняется startup ConfigMap hash и Pod template через Git/Argo.
