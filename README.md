# Production Configuration Lab — local release & demo

Один Spring Boot backend, две реплики в kind, один `prod` профиль. Три независимых механизма: GitOps + Rolling Update для startup, Config Server + RabbitMQ Bus для runtime, PostgreSQL operational flag для фоновых задач. Watcher исключён. Стенд локальный; исходные конфигурационные GitHub-репозитории остаются удалёнными.

## Запуск

Docker Desktop (Linux engine ARM64/AMD64), JDK 25 для сборки, Gradle Wrapper, Git, curl, jq, openssl, Python 3, lsof, shasum и версии kind/Helm/kubectl согласно `versions.env`. Docker: минимум 4 CPU и 5 GiB RAM для preflight, для нагрузочных тестов нужен откалиброванный бюджет. Нужен доступ к GitHub и первоначальным зависимостям/образам. Registry `registry:3` работает только на loopback хоста; оба прикладных образа публикуются по локальным digest.

```bash
make release     # тесты, bootJar, Docker build/push, GitOps promotion
make up          # первый запуск или восстановление локального окружения
make reset       # явно привести heap, policy и flag к baseline перед репетицией
make demo CASE=1
make demo CASE=2
make demo CASE=3
```

При повторном запуске достаточно `make up`: он использует опубликованные образы и актуальный Git, не делает push, build или reset. При изменении кода — `make release`. Для отдельной проверки — `make test`; для полной автоматической регрессии — `make e2e` (включает reset). `make down` останавливает существующие контейнеры узлов kind, сохраняя Registry, PVC, Git и evidence; `make up` пытается запустить те же ID, не пересоздавая кластер. Stop/start kind через Docker — локальный workaround, не штатный API kind; проверить на своей машине. Не удалять кластер при ошибке.

## Интерфейсы

| Сервис | URL |
|---|---|
| Shop | http://127.0.0.1:18080 |
| Grafana | http://127.0.0.1:13000 |
| Argo CD | https://127.0.0.1:18443 |
| Config Server (защищённый Bus Refresh) | http://127.0.0.1:18888 |
| Prometheus | http://127.0.0.1:19090 |
| Alertmanager | http://127.0.0.1:19093 |
| Registry | http://127.0.0.1:5001 |

Новые kind-кластеры используют loopback port mappings; существующий кластер без них сохраняется и автоматически получает supervisor port-forward. Config Server всегда доступен только через локальный port-forward. При миграции остановить ранее запущенный в отдельном терминале `make ports` через Ctrl+C. `make up` создаёт игнорируемый `http/http-client.private.env.json` (0600), в IDE выбрать environment `config-lab`.

## Конфигурационные Git-репозитории

- `.lab/repos/gitops-demo` — `Sheventon/production-config-gitops`, манифесты Deployment/Kustomize.
- `.lab/repos/config-demo` — `Sheventon/production-config-properties`, прикладная политика.

Доступ на чтение публичный, запись через ограниченный host Git credential или `.lab/config-lab/credentials/github-token` (0600). Только явные release/reset/e2e и ручные изменения оператора могут изменять согласованные demo-репозитории. Не добавлять токены в Git. Release проверяет обе сборки, публикует образы, обновляет в GitOps только image digest и imagePullPolicy, инициализирует seed только при отсутствии main. Никаких force-push. Если локальный checkout расходится с remote, сначала разобраться с изменениями.

## Что показывать

[Краткий runbook](docs/demo-runbook.md): одна команда запуска на кейс, далее Git/HTTP и Grafana. [Метрики](docs/metrics.md): четыре компактных дашборда. [Решение о миграции](docs/LOCAL_SIMPLIFICATION.md): ограничения, порядок проверки и сохранённые инварианты. [Историческая спецификация](docs/SPECIFICATION.md) содержит первоначальные требования; её старые имена Make targets/формат дашбордов заменены новым контрактом. Исторический PASS не подтверждает текущую редакцию.
