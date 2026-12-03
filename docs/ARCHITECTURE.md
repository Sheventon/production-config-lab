# Архитектура v3.0 · предложение этапа 00

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


Утверждена для кейсов 1–3. Контракты и численные цели заданы в [ТЗ](SPECIFICATION.md). Статус реализации и расхождения с рабочим деревом приведены в [плане](IMPLEMENTATION_PLAN.md). Здесь описан проект конечного стенда.

## Что работает в стенде

Один Gradle-модуль `apps/demo-app` поставляет business JAR и image. Service направляет трафик на один Deployment с двумя репликами. В каждой JVM работают Spring MVC, один Hikari pool, обработчик статуса, запись заказов, job и локальный кэш. Обе реплики используют одну business DB. Второй исполняемый модуль `apps/config-server` обслуживает инфраструктуру. Для core достаточно PostgreSQL, Argo CD, WireMock, Config Server, RabbitMQ, Prometheus, kube-state-metrics, Alertmanager и Grafana. Admin Server в предлагаемый набор не входит.

| Граница в demo-app | HTTP и данные |
|---|---|
| `workload` | GET `/api/demo/work?durationMs=100`, диапазон 0..500 мс, ограниченные CPU/аллокации и параллелизм, UID, actual max heap, checksum и elapsedMs. |
| `status`, `config` | GET `/api/demo/payment-status/{externalId}`, ограниченный ID, один downstream GET `/provider/status/{id}` на попытку. 200 KNOWN либо 202 UNKNOWN при timeout/transient failure, число попыток, elapsedMs, revision. |
| `orders` | POST `/api/orders`, whitelist категорий, положительные ограниченные amountMinor и quantity. Обычная JPA entity, DTO records, 201 CREATED с orderId и podUid после commit. GET `/api/orders/{orderId}` возвращает заказ или 404. |
| `flags` | Spring Security и operator token для GET/PUT `/internal/admin/flags/report-generation-enabled`. GET читает строку БД. PUT принимает строго boolean и возвращает сохранённые enabled/revision/updatedAt после commit. Неверное тело 400, неизвестный ключ 404, недоступная БД 503. |
| `report` | В существующем пакете соседствуют отдельный планировщик, транзакционный сервис агрегации и GET `/api/demo/reports?limit=1000`. GET формирует ограниченные синтетические строки с requestedLimit/effectiveLimit/returnedCount/revision. Фоновый сервис обновляет настоящую sales_summary. |
| `observability` | Защищённый GET `/internal/demo/state` на каждом Pod читает актуальные snapshots, UID/name, mode, JVM start и Runtime.maxMemory(). Actuator предоставляет probes, info и scrape. Ошибки API имеют ограниченный JSON без stack trace и значений Secret. |

## Владельцы и приоритет

| Данные | Источник и момент применения | Как проверить |
|---|---|---|
| Heap, limits/requests, replicas, профиль, bootstrap URLs | gitops-demo/main, startup ConfigMap и Pod template. JVM читает env при старте | Отрендеренный envFrom с hash, Deployment и runtime heap на двух новых UID |
| Таймауты, retry, revision, уровень логирования пакета status в prod | config-demo/main, профильный YAML через обязательный Config Data import. Остальные startup-конфиги исключают эти ключи | Проверить raw ключи целиком в профильном source, происхождение effective полей, удаление ключа и конфликт env/CLI. При ошибке policy остаётся LKG |
| Размер batch, fixed delay, pool/acquire/statement timeout, poll/stale | Один startup-источник в GitOps overlay. После калибровки параметры фиксируются на весь ON/OFF/ON | Записать значения и ресурсы в профиль запуска |
| report-generation-enabled | Только строка PostgreSQL. PUT фиксирует desired, отдельный poll в каждой JVM обновляет локальный snapshot | Сравнить authoritative GET и два per-Pod state с возрастом и причиной effective OFF |
| Credentials, operator token | Сгенерированные Secrets, ссылки secretKeyRef, публичное Git-чтение и ограниченный host push-доступ | Smoke прав, защита management/API, проверка логов и manifests |
| Заказы и агрегаты | Таблицы business DB, собственные транзакции | Сверка committed orders с backlog и sales_summary |

В Spring Boot OS env, system properties и CLI способны перекрывать Config Data. При наличии дубликата архивируем только имя ключа и тип источника. Для policy требуем полный набор из одного разрешённого источника. При cold start нарушение блокирует запуск, при refresh сохраняется рабочая политика. Проверяем manifest/CLI, включая relaxed binding, и тестируем фактический winner в prod и local. Порядок публикации Environment и публикация прикладного snapshot имеют разные границы. [Spring Boot Externalized Configuration](https://docs.spring.io/spring-boot/reference/features/external-config.html)

## Что видно в YAML при показе

Фрагменты ниже задают форму будущего стенда. Полные рабочие файлы и их текущий статус перечислены в CODE_MAP. Корневой selector указывает на prod overlay.

```yaml
# Argo Application, внутри spec
source:
  repoURL: https://github.com/Sheventon/production-config-gitops.git
  targetRevision: main
  path: .
syncPolicy:
  automated: {prune: true, selfHeal: true}
  syncOptions: [PruneLast=true]
```

```yaml
# overlays/prod/kustomization.yaml (фрагмент)
configMapGenerator:
  - name: demo-bootstrap
    literals:
      - JAVA_TOOL_OPTIONS=-Xmx256m
      - SPRING_PROFILES_ACTIVE=prod
```

```yaml
# application-prod.yml клиента (фрагмент)
spring:
  config:
    import: "configserver:${LAB_CONFIG_URL:http://config-server.platform.svc.cluster.local:8888}"
  cloud:
    config: {enabled: true, label: main}
    bus:
      enabled: true
      id: "production-config-demo:8080:${POD_UID}"
      destination: config-lab-bus
```

## Порядок запуска итогового core

1. Preflight измеряет Docker CPU/RAM, доступные порты, инструменты, registry/архитектуру и место на surge. Сборка и загрузка закреплённых business/config-server images в именованный kind. Изолированный kubeconfig, проверка context и кластера перед каждой серией изменений, namespaces demo/platform/monitoring/argocd.
2. Закреплённые manifests/charts ставят PostgreSQL с отдельной business ролью, RabbitMQ, WireMock. Генерация Secrets вне Git и логов. Использовать два GitHub repo пользователя, seed main и live clones с постоянными HTTPS origins. Публичные readers работают без credentials, host PAT не передаётся в Kubernetes.
3. Config Server на 8888 читает Git с clone-on-start, force-pull, default-label main, ограниченным timeout и refresh-rate 0. Проверить ответ /production-config-demo/prod/main, проверить отдельный локальный защищённый POST busrefresh/production-config-demo:**. Сервер стартует независимо от business app.
4. AppProject ограничивает repo и namespace. Application читает main, path «.». Корневой kustomization указывает ровно один overlay, обычно overlays/prod. Automated sync/selfHeal и lab prune/PruneLast. В base читаемые Deployment/Service. Argo создаёт приложение. Liquibase + validate, валидный initial snapshot и две Ready JVM. Для гонки первого старта сохранить регрессию из [ADR 0003](adr/0003-schema-startup-lock.md).
5. Prometheus SD на каждый Pod, KSM, Alertmanager и provisioned Grafana. Smoke insert/read, реальный status GET, ON/fresh на каждой JVM, обработка seed, оба scrape targets и dashboards. Port-forward только на loopback, с контролем PID и timeout. Повторный bootstrap проверяет состояние до записи и бережёт данные.

## Три изменения в одном prod

**1. Heap.** В live overlays/prod/kustomization.yaml меняется literal JAVA_TOOL_OPTIONS от -Xmx256m до -Xmx512m, в base/deployment.yaml memory limit от 512Mi до 1Gi. Kustomize переписывает ссылку envFrom на ConfigMap с новым hash. Изменённый Pod template запускает RollingUpdate с maxSurge 1, maxUnavailable 0 и двумя постоянными репликами. Результат доказывают новый ReplicaSet, два новых Ready UID, actual heap с допуском на округление, limit и прежний imageID. Rollback отдельным Git commit. [Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/) · [Argo automated sync](https://argo-cd.readthedocs.io/en/stable/user-guide/auto_sync/)

**2. Статус.** required Config Client prod/main, уникальный Bus ID на Pod UID, один lab destination и независимые подписки. YAML edit → GitHub commit/push (`case2-change`) сохраняет прежнюю running policy. Отдельный `case2-refresh` делает bearer-protected POST /actuator/busrefresh/production-config-demo:** через loopback port-forward. Стандартный Bus AMQP/RabbitMQ доставляет event обеим JVM, каждая fetch Config Server. Проверяются event ID, received/effective SHA и фактический HTTP. Gitea, Monitor, webhook и публичный management отсутствуют. RefreshScope candidate, stable atomic singleton, LKG, capture once и singleton transport сохраняются. Git push и Bus Refresh имеют разные Grafana annotations и evidence timestamps.

WireMock переключается через локальный Admin API с 50 на 6000 мс. При неизменном fault до Git push ожидаем 202 за два GET с read timeout 4 с, после — 202 за один GET с timeout 1 с. Journal сопоставляется с уникальным probe ID, счётчиками и временем. Fault-off возвращает KNOWN. Rollback значений и восстановление после invalid выполняются новыми semantic revision. Потерю события и недоступность сервера проверяем отдельно для уже работающей и новой JVM. [Решение о snapshot и Feign](adr/0002-effective-policy.md)

**3. Фоновые отчёты.** Единственный ключ report-generation-enabled, baseline true/revision 1 из Liquibase. Отдельный Spring bean выполняет bounded poll каждые 3 с. При удачном чтении публикует immutable snapshot атомарно, в том числе обновляет свежесть при прежней revision. Для age используем монотонный отсчёт, для диагностики также UTC последнего успеха. Ошибка сохраняет прежнее время. При отсутствии строки/инициализации или возрасте >15 с effective OFF. Более старая revision отвергается без продления свежести. При восстановлении свежий snapshot снова действует. Операторский PUT сериализуется row lock в короткой транзакции. Изменение boolean увеличивает revision и ставит updated_at по часам БД, повтор возвращает текущую строку. API не обновляет cache в обработавшей запрос JVM. Общая БД должна быть доступна для PUT.

У job и poll отдельные потоки исполнения (один стандартный Spring scheduler с двумя потоками и двумя fixed-delay задачами). Один batch на JVM, один общий ограниченный пул БД с конечным acquire timeout. До допуска job читает effective flag и учитывает shutdown. Чтение флага и регистрация допуска/in-flight согласованы с публикацией OFF в короткой локальной критической секции. SQL выполняется за её пределами. При OFF scheduler считает пропущенный tick. При завершении работы приложения закрывается допуск, начатая транзакция успевает завершиться или откатывается. Причины, тесты гонок и сверка БД описаны в [ADR о batch](adr/0004-report-batch.md).

## Доказательство под нагрузкой

k6 Job обращается к Service DNS, constant-arrival-rate, фиксированные RATE/DURATION, timeout, seed и VU, одна активная нагрузка. Стартовые профили §11 — work 20/с, status 8/с (от 100 VU), orders 15–40/с. Для low-load допускается предварительная калибровка. Сохранить параметры, RPS, dropped iterations, реальные ошибки, journal и трафик по обеим репликам. Для case3 сначала накопить ограниченный backlog и подтвердить начисления на двух Pod. Сравнивать ON/OFF/ON при тех же ресурсах, batch, окнах и offered rate. Без наблюдаемой конкуренции требуется повторная калибровка перед публичной репетицией. [k6 arrival rate](https://grafana.com/docs/k6/latest/using-k6/scenarios/executors/constant-arrival-rate/)

Observer до ручного действия фиксирует UID/name/JVM start/imageID и effective на каждом Pod. T0 — ack push или commit подтверждённого PUT, T1 — наблюдаемая доставка при наличии, T2 — первый effective, T3 — весь ожидаемый набор, T4 для OFF — завершение всех допущенных batch. Опрос 0,5–2 с с UTC-временем и границами погрешности, ручная метка с задержкой. Смена UID в hot-интервале делает эксперимент недействительным. Цели T3−T0 по кейсам 120/15/15/30 с, drain измеряется отдельно. Храним before/after/timeline/verification/k6-summary и logs в artifacts/<run-id>/caseN/. Grafana показывает фактические аннотации и прогресс, диагностические выводы доступны в evidence. Автоматизация и оператор используют один Git/API механизм. Пути приведены в [карте показа](CODE_MAP.md).

Probes на основном порту. Liveness зависит только от JVM, readiness требует завершённого startup и валидной initial config. Во время работы сбой зависимостей отражается в API/диагностике. 30 с на фазу graceful shutdown, 60 с pod grace как исходные настройки. Проверить SIGTERM под k6 и во время транзакции, закрытие допуска, дренирование и запас времени. Общую DB outage, возможности защиты локального kind и ограничения наблюдений учитывать в [ограничениях](limitations.md).

## Фактическая реализация этапа 02

Локально проверены workload/status/orders/reports, три таблицы и seed, validation/error JSON, actual JVM diagnostics и token security. Значения order request ограничены category BOOKS/ELECTRONICS/HOME, amountMinor 1..100000000 (итог заказа), quantity 1..100. Report GET принимает limit 1..1000 и возвращает до 500 синтетических строк. Переменная DEMO_OPERATOR_TOKEN обязательна для запуска.

Обычный OrderService является transaction proxy. Контроллер создаёт 201 только после успешного возврата из него. Counter demo_orders_committed_total увеличивается в afterCommit. Ошибка deferred DB constraint при commit возвращает 503 и не меняет committed counter. Текущий local-профиль выключает Config Client/Bus, использует baseline 4 с/2 attempts и использует тот же actual operational flag/cache/job, что и prod. Refresh delivery реализована на 05, operational toggle — на 06.

## Временное подключение этапа 03

GitOps prod overlay до 05 использует профиль baseline с локальной status policy и выключенными Config Client/Bus. Secret operator-api предоставляет DEMO_OPERATOR_TOKEN. Requests приложения 250m CPU/384Mi memory на реплику, limit 1 CPU/512Mi, surge максимум одна дополнительная реплика. Docker budget и фактические requests сохранены в evidence. Итоговый prod wiring и worker нагрузка ещё проходят следующие этапы. Исторический Config Server/RabbitMQ сохранены, зависимости baseline от них нет.

## Подключение prod на этапе 05

Prod startup требует Config Server, invalid candidate запрещает initial readiness. При runtime refresh LKG остаётся в stable effective singleton. Config Server читает публичный GitHub. Отдельный локальный bearer-protected Bus Refresh публикует стандартное событие с destination production-config-demo:** через RabbitMQ. Monitor и webhook отсутствуют. Доставка в обе JVM подтверждается одним event UUID и effective HTTP probes.

StatusPolicy — record, PaymentStatusService использует один экземпляр на операцию. ApiJsonConfiguration сохраняет строгий REST JSON и игнорирует только timestamp штатных Bus event types при чтении. Hikari/transport сохраняют identity на refresh. На этапе06 добавлены stable flag cache и два обычных scheduler; их сохранение при Config refresh проверено интеграционным ContextRefresher test и cross-case evidence.

Путь отложенного применения и повторной доставки проверяется отдельным targeted busrefresh. При Config Server outage работающие JVM используют LKG, новая JVM с обязательным import завершается с ошибкой. In-memory LKG не переносится между JVM.

## GitHub startup timeout · уточнение 2 декабря 2026

Получение конфигурации — startup/infra setting GitOps. Prod ConfigMap задаёт `SPRING_CLOUD_CONFIG_REQUEST_READ_TIMEOUT=15000`, стандартный Spring env priority перекрывает fallback `request-read-timeout: 5000` в client YAML. Это время чтения Config Server, не `demo.status-policy.read-timeout` downstream API. Последний по-прежнему принадлежит только Config repo. Git backend connection timeout 10 с, Config Client connect timeout 1500 мс. Значения ограничены, required import и fail-fast сохраняются. Первый GitHub rollout выявил реальные startup read timeouts на 5 с, это основание изменения. Более длинный startup timeout не гарантирует доступность GitHub. Образ для этой правки не перестраивается, меняется startup ConfigMap hash и Pod template через Git/Argo.

## Этап 06 · actual flag/job boundaries

Один business image/Deployment с двумя JVM сохранён. FeatureFlagService/Repository/Entity отвечают за authoritative JPA GET/PUT одной строки и serialized monotonic revision. FeatureFlagCache — отдельный stable singleton с atomic immutable snapshot, poll 3s и stale 15s; DB/read failure не продлевает freshness. Обычный бизнес-request не читает флаг из DB. ReportGenerationJob допускает batch под тем же коротким monitor, которым cache публикует poll result. Вся SQL работа выполняется вне monitor в отдельном транзакционном ReportService. JDBC/JPA используют общий datasource/transaction manager. На одну JVM допускается максимум один batch. После proxy commit учитываются processed rows, ошибки не учитываются как успех.

Два стандартных scheduler с одним thread каждый разделяют poll и batch/backlog. На shutdown новый batch не допускается, bounded начатая операция дренируется либо откатывается. Batch timeout 5s Spring transaction, server statement_timeout 3s/lock_timeout 1s, pool acquire 2s. Backlog query read transaction ограничена 2s. PostgreSQL 16 не имеет отдельного server transaction_timeout, поэтому не заявляется жёсткий серверный wall-clock deadline всей транзакции. Обычные order transactions остаются прежними.

Startup owner — application.yml defaults и явные GitOps env overrides, фиксируемые до сравнения: DEMO_DB_POOL_SIZE=4, DEMO_REPORT_BATCH_SIZE=1000, DEMO_REPORT_INTERVAL=100ms. Dynamic owner флага — только feature_flags. Config Server status policy и runtime flag не дублируются в других источниках. Миграции 002/003 уже соответствовали схеме и остаются с прежними checksum.

## Monitoring · этап 08

Существующий Prometheus остаётся единственным datasource. Kubernetes Pod SD scrapes обе JVM независимо от readiness, с namespace/pod labels. Namespaced RBAC разрешает только Pod discovery в demo/platform. Config Server экспортирует Actuator Prometheus через registry из существующего BOM; RabbitMQ использует штатный rabbitmq_prometheus на 15692. KSM 2.20.0 читает только pods/deployments/replicasets/statefulsets в четырёх lab namespaces; без secrets и cluster-wide read. KSM readiness — наблюдение Kubernetes, не доказательство успешного SQL/Git запроса. DB integration дополнительно видна через real order commits, flag sync и Hikari.

Небольшой lab-monitoring Helm chart устанавливает Grafana, KSM и Alertmanager. Readable provisioning YAML и пять статических JSON хранятся в infra/charts/monitoring/files. Это инфраструктура, business Deployment/image не меняются. Grafana SQLite/annotations сохраняются в PVC; Prometheus хранит 24h/512MB в emptyDir и теряет историю при пересоздании Pod, evidence остаётся в artifacts. Alertmanager UI/API — локальный receiver без внешних уведомлений.

Grafana anonymous Viewer допускается только на локальном стенде; write APIs защищены. Generated admin password — Secret и private host file. Annotation service account имеет org role None и Edit только на folder config-lab. Payload содержит dashboardUID и bounded case/event tags. Org-wide annotation и admin API дают 403. Скрипты сохраняют фактический epoch/timeline перед обращением к Grafana; отказ API не отменяет Git/API action и явно записывается. Token не передаётся бизнес-приложению или Git.

Последнее задание 08 возвращает только INACTIVE lab-watcher dashboard. Watcher-код, overlay и extra run остаются исключёнными. Core readiness/full deliverable не следуют из одного monitoring PASS; общая репетиция остаётся отдельной работой.

## Операторские границы этапа09

Makefile делегирует старым case helpers. Общие load/manual entry points не меняют бизнес-механизм: GitOps остаётся владельцем startup, Config repo+native Bus — status policy, protected API+DB poll — flag. Reset delegates этим же owner paths, seed только в case3-prepare. Core e2e использует готовый stand без build/install/profile switch. Local port-forward supervisors переживают replacement Service Pod, не вмешиваясь в k6 Service DNS traffic. SourceMaps и команды обновлены; GUI IDE review отдельно BLOCKED, CLI proof не выдаётся за GUI. Watcher/extra commands исключены пользователем.
