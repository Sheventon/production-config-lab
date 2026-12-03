# Проверенные версии · этап 01 · 2 декабря 2026

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


Этап 01 — PASS. Разрешены согласованные GA-зависимости с strict locking, собраны оба приложения, запущен бизнес-JAR и бизнес-образ. Фактическая [evidence](../artifacts/v3-phase01/verification.json) относится к этому дереву. Проверка механизмов на двух Pod относится к следующим этапам.

| Компонент | Версия | Подтверждение |
|---|---|---|
| JDK хоста и toolchain | Temurin 25.0.4.1+1, macOS arm64 | build/build.log, javaToolchains; Spring startup в logs/host-startup.log |
| Gradle | 9.9.3 | Wrapper и официальный ZIP checksum 4f2135b741f272acc88c168a52202a0a63fceee0cd61ee753da79694cd2b1e4b |
| Wrapper JAR | Для Gradle 9.9.3 | checksum 621008afc4f5d59357fcf06ffa644dd5aade5e091bdc363742710445f73cdaf8 совпал с официальным |
| Spring Boot | 4.1.3 | GA POM HTTP 200 с Maven Central, catalog, strict locks и реальная сборка/startup |
| Spring Cloud BOM | 2025.1.4 | GA POM HTTP 200, оба графа в build/resolution.log |
| Config Client/Server | 5.0.6 | Lockfiles, dependency graphs, точные Server POM HTTP 200; Monitor удалён по решению пользователя |
| Commons / Bus / Stream / OpenFeign | 5.0.4 | Выбраны Cloud BOM. CompositeCompatibilityVerifier зарегистрирован, smoke assertion и startup debug подтверждены |
| OpenFeign core / HC5 | 13.6.1 | Lockfile и разрешённый runtimeClasspath |
| Framework / Tomcat | 7.0.11 / 11.0.27 | Lockfile и runtimeClasspath |
| Micrometer | 1.17.3 | Lockfile и фактический scrape JVM |
| JUnit Jupiter / Platform | 6.0.3 | Boot BOM, testRuntimeClasspath, 14 выполненных тестов с нулём ошибок и пропусков |
| PostgreSQL test fixture | Закреплённый digest из versions.env, postgres:16.13-bookworm | Testcontainers startup и SQL migration при smoke. Фикстура изолирована от lab DB |
| Docker | Engine 29.8.2 на ARM64 | Обе сборки и фактические запуски |
| JRE base image | eclipse-temurin:25.0.4.1_1-jre-noble | OCI index sha256:ce8543ddd3070ccbeaac2106a74c9387ddeb8d47a1c43348345715c1ef245c7f |
| linux/arm64 | Native | Manifest sha256:86e059e21fae0125208fdb605204013eb4d479e7d25e2da591e0a12004ba04e0, image inspect, java -version, пять HTTP endpoints и graceful shutdown |
| linux/amd64 | Эмуляция на ARM64 | Manifest sha256:4b027e62bb745df72c783a5675645738bc445b9c9cf2ee8ee9719b0e0ca60ba2, image inspect, те же endpoints и shutdown |

Модули сборки — demo-app и config-server. Бизнес-JAR один, обычный jar task отключён. Пустой Admin Server исключён из settings. В Dockerfile сохранены закреплённая база, non-root USER и exec-form ENTRYPOINT. Первая сборка дала 13 unit/context-тестов, отдельный startup smoke добавил один интеграционный тест с @DisplayName.

## Выполненные команды и evidence

Все пути ниже относительно artifacts/v3-phase01/. Полный [список команд](../artifacts/v3-phase01/commands.sh) содержит настройки JAVA_HOME/GRADLE_USER_HOME. Вызовы требуют Docker и доступа Maven Central.

| Проверка | Результат | Файл |
|---|---|---|
| ./gradlew clean test bootJar javaToolchains | PASS | build/build.log, tests/*.xml |
| ./gradlew --refresh-dependencies :apps:demo-app:dependencies :apps:config-server:dependencies projects | PASS, два реальных модуля, strict constraints, отсутствуют FAILED/SNAPSHOT | build/resolution.log |
| curl официальных checksum и shasum двух файлов | PASS | build/{distribution,wrapper}.sha256, build/checksum-check.txt |
| ./gradlew :apps:demo-app:integrationTest --tests com.example.configdemo.ApplicationSmokeTest | PASS | build/smoke-test.log, tests/TEST-com.example.configdemo.ApplicationSmokeTest.xml |
| python3 artifacts/v3-phase01/official-artifacts.py | PASS, четыре точных GA POM с HTTP 200 | build/official-artifacts.json, build/*.pom |
| docker buildx imagetools inspect закреплённого index | PASS | build/base-image.txt |
| docker build --platform linux/arm64 … и linux/amd64 … | PASS, один JAR | build/docker-{arm64,amd64}.log |
| python3 artifacts/v3-phase01/process-smoke.py | PASS, host и оба image | smoke-summary.json, host-*.txt, docker-*.txt, logs/*-startup.log, build/docker-*-identity.json |

Local-профиль текущего приложения использует PostgreSQL. Для smoke создаётся временный контейнер с loopback-портом. Host JAR и оба образа выполняют настоящий startup с Liquibase/JPA и включённым verifier. WireMock, Config Server, RabbitMQ и Kubernetes для этого теста не требуются. Runner завершает свои JVM/контейнеры и удаляет свою тестовую сеть.

## Первичные источники и пределы подтверждения

Gradle документирует JVM 25 начиная с 9.1.0. Матрица Spring Cloud train 2025.1 включает Boot 4.1.x/4.0.x. Закреплённый graph проверен исполнением и verifier. [Gradle](https://docs.gradle.org/current/userguide/compatibility.html) · [Spring Cloud](https://github.com/spring-cloud/spring-cloud-release/wiki/Supported-Versions) · [Boot 4.1.3 GA](https://spring.io/blog/2026/11/20/spring-boot-4-1-3-available-now/)

Checksum получены с services.gradle.org, POM с repo.maven.apache.org. URL и SHA POM сохранены в official-artifacts.json. Механизмы Config/Bus, event order и фактическое применение Feign Options проверяются на этапе 05. PostgreSQL batch/poll — на 06. Версии Grafana/KSM/Alertmanager и полный инфраструктурный набор проверяются до установки на своих этапах. Watcher исключён пользователем.

Первый sandbox-запуск Gradle получил SocketException: Operation not permitted. Загрузка checksum в sandbox получила DNS error. Повторные запуски с разрешённым доступом завершились успешно. Незакрытых блокеров этапа 01 нет.

## Дополнение этапа 02

Добавлен spring-boot-starter-security 4.1.3 из существующего Boot BOM, Spring Security core/web/config/crypto **7.1.3**. Catalog и strict lockfile обновлены штатным --write-locks. Новые версия или override BOM не потребовались. [Разрешение зависимостей](../artifacts/v3-phase02/dependencies.log) и [сборка/integration](../artifacts/v3-phase02/build-tests.log) подтверждают MVC/JPA/Security/Feign на этом classpath.

Дополнительная ручная проверка Config/Bus, Kubernetes и свежести флага остаётся NOT RUN. Два образа из этапа 01 относятся к его SHA JAR. На этапе 02 проверено изменённое приложение в JVM с настоящими PostgreSQL и WireMock Testcontainers.

## Дополнение этапа 03

В существующем ARM64 kind config-lab реально работают pinned PostgreSQL, WireMock, Gitea, Argo и Prometheus. Node Kubernetes 1.36.4, kind CLI 0.33.0, Helm 3.20.2, kubectl 1.37.0. Использованы digest из versions.env, Argo chart 10.20.2 сверён с ARGO_CHART_SHA256 и linted/rendered. Business image имеет один фактический imageID на двух Pod, зафиксированный в [inventory](../artifacts/v3-phase03/verification.json). Runtime images и resource requests в [workloads](../artifacts/v3-phase03/workloads.json). Config Server/RabbitMQ унаследованы от прежнего запуска и baseline не требуются. Для этого этапа новая AMD64 Kubernetes проверка — NOT RUN.

## Проверка Config/Bus этапа 05

GA-версии сохранены: Boot 4.1.3, Cloud BOM 2025.1.4, Config Server/Monitor/Client 5.0.6, Commons/Bus/Stream/OpenFeign 5.0.4, Feign HC5/core 13.6.1, Jackson Databind 3.1.8. Verifier включён. Test dependencies Config Server добавлены из тех же BOM, locks обновлены штатным --write-locks.

Фактические тесты на Monitor JAR подтверждают поведение native Gitea extractor и HMAC; документация описывает SPI override. Required import и Bus sender/consumers реально запущены в ARM64 kind. Первичный запуск выявил строгую обработку timestamp, исправление проверено через штатный Bus converter. Профиль prod получает одну policy из remote source, без дублирования динамических ключей в env. [Monitor 5.0](https://docs.spring.io/spring-cloud-config/reference/5.0/server/push-notifications-and-bus.html), [ContextRefresher 5.0.4](https://raw.githubusercontent.com/spring-cloud/spring-cloud-commons/v5.0.4/spring-cloud-context/src/main/java/org/springframework/cloud/context/refresh/ContextRefresher.java), [действующий ADR 0006](adr/0006-github-manual-bus.md).

## GitHub / local Bus Refresh · 2 декабря 2026

GA/BOM версии сохранены. Actual runtime resolution находится в `artifacts/v3-github-manual-bus/server-runtime-dependencies.log`. Config Server/Client 5.0.6, Bus 5.0.4, JGit 7.4.0.202509020913-r получены из согласованных BOM/locks. Config Monitor отсутствует и в graph, и в BOOT-INF/lib server JAR. Verifier включён. 61 wrapper unit/integration checks прошли на JDK 25, реальные prod/JGit/Bus запущены в ARM64 kind. Новая AMD64 runtime проверка — NOT RUN.

JGit — транзитивная Java-библиотека Git backend Config Server. У неё нет отдельного Deployment. Образ Config Server запускается USER 10001, `XDG_CONFIG_HOME=/tmp/.config` даёт доступный для записи служебный cache/config path. Отсутствие прежнего filesystem error проверено в runtime. Base image digest и exec ENTRYPOINT сохранены.

Собственные chart versions lab-core 0.4.0 и config-bus 0.6.0 отражают удаление Gitea, смену GitHub backend и защищённый локальный Bus Refresh. Upstream chart/image versions не менялись. GitHub API/read Git и обычный push проверены на двух repo пользователя. PAT хранится на host, Kubernetes readers не получают Git credentials.

Нормативные механизмы описаны в [Config Server Git backend 5.0](https://docs.spring.io/spring-cloud-config/reference/5.0/server/environment-repository/git-backend.html), [Bus endpoints 5.0](https://docs.spring.io/spring-cloud-bus/reference/5.0/spring-cloud-bus/bus-endpoints.html) и [Bus addressing](https://docs.spring.io/spring-cloud-bus/reference/spring-cloud-bus/addressing.html). Фактическая совместимость нового маршрута подтверждается `artifacts/github-case2-fixed/case2/verification.json`, не выводится только из документации.

## Этап 06

Новые зависимости/модули не добавлялись, GA/BOM/Wrapper checksum и locks сохранены. На существующем ARM64 kind и JDK 25 проверены JPA pessimistic lock/@Version, совместная JpaTransactionManager/JdbcClient transaction, SKIP LOCKED, реальный rollback/timeout, раздельные ThreadPoolTaskScheduler и полный ContextRefresher. 81 distinct JUnit check и targeted rerun 9 PostgreSQL checks PASS. Testcontainers PostgreSQL fixture привязан только к 127.0.0.1. Business imageID нового кода зафиксирован в artifacts/v3-phase06/verification.json, в case3 оба Pod/JVM/imageID неизменны. Новая AMD64 runtime проверка NOT RUN.

## Этап 08 · проверено 2 декабря 2026

Новые infra releases подтверждены GitHub release API: prerelease=false, registry manifests разрешены и images реально запущены на Linux ARM64 в существующем kind. AMD64 присутствует в manifest list; запуск AMD64 NOT RUN. KSM API/watch проверен на ограниченных resources текущего Kubernetes 1.36.4, это не заявление полной совместимости любых API/версий. Base Java/BOM/verifier не менялись.

| Компонент | Pin / actual результат |
|---|---|
| Grafana | 13.3.2 @ sha256:81556409ba48b2b922e0adb69a2511337d8ba7578f11962eefa6149a2d815101; file provisioning, folder permissions, legacy annotation API, datasource queries реально проверены |
| kube-state-metrics | 2.20.0 @ sha256:42cfe3723a5f058171c627537fb57a3ea0f26e4380fa18555a95cb1a1b4cfc5b; four namespaces, bounded resource types; list/watch без forbidden errors |
| Alertmanager | 0.35.1 @ sha256:4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36; amtool и реальные firing/resolved receipts |
| Prometheus | Существующий 3.11.2 digest сохранён; promtool config/rules/unit tests PASS, API/actual samples PASS |
| RabbitMQ | Существующий 4.2.5 digest сохранён, штатный rabbitmq_prometheus порт15692; real scrape, stop_app/start_app recovery |
| Config Server registry | micrometer-registry-prometheus 1.17.3 / prometheus-client 1.7.0 из прежнего Boot4.1.3 BOM; strict locks для всех конфигураций, 10 filter tests, actual startup/scrape. Версии Spring/Java не изменены |
| Local Helm charts | lab-core0.5.0, config-bus0.7.0, lab-monitoring0.1.0; реальные lint/template/server dry-run, repeat install |

Первый server build с locks только runtimeClasspath получил ожидаемый strict-lock FAIL для productionRuntimeClasspath/testRuntimeClasspath. `:apps:config-server:dependencies --write-locks` обновил все конфигурации; build/test повторён успешно. Первое infra upgrade использовало прежний server JAR, затем собран и развёрнут новый config-lab-server:lab-e1a368bd5fe4700013ba с registry; business image не пересобирался/не заменялся.

Источники: [Grafana release](https://github.com/grafana/grafana/releases/tag/v13.3.2), [KSM release](https://github.com/kubernetes/kube-state-metrics/releases/tag/v2.20.0), [Alertmanager release](https://github.com/prometheus/alertmanager/releases/tag/v0.35.1), [Grafana provisioning](https://grafana.com/docs/grafana/latest/administration/provisioning/), [service accounts/roles](https://grafana.com/docs/grafana/latest/administration/service-accounts/), [RabbitMQ native monitoring](https://www.rabbitmq.com/docs/prometheus), [KSM supported metrics/resources](https://github.com/kubernetes/kube-state-metrics). Registry inspection/pull logs и release metadata: artifacts/v3-phase08/versions. Статус runtime API подтверждает конкретные использованные механизмы, не весь upstream API.


## Этап10 · повторная проверка3 декабря2026

Версии/BOM/locks/checksums не менялись. Свежий `clean test bootJar integrationTest` на JDK25:81JUnit,0failures/errors/skips,16executed tasks. SHA wrapper JAR/distribution вновь совпали с official reference этапа01 (новый network GA lookup не выполнялся). `artifacts/v3-phase10/build/{junit,checksums}.json`; runtime matrices — infra inventory/index в том же run. Текущий business image native ARM64 прежний0d8adcb; current AMD64 runtime NOT RUN, skeleton AMD64 этапа01 относится к другому JAR. Это проверка перечисленных сценариев на exact stack, не заявление совместимости любых patch/upstream API.
