# Production Configuration Lab v3.0

Три кейса на одном prod стенде: GitOps меняет heap с Rolling Update; Config Server + RabbitMQ Bus меняют реальный HTTP timeout без рестарта; boolean в PostgreSQL приостанавливает SQL агрегацию заказов. Один business JAR/image, один Deployment, две реплики. Config Server — отдельное infra-приложение. Watcher исключён; его dashboard только INACTIVE.

Этап10: свежие build/tests и повторный bootstrap проверяются в [результатах](docs/results.md), окончательная готовность — [матрица32 AC](docs/ACCEPTANCE_CRITERIA.md). GUI/human review и чистая установка не следуют из E2E PASS. Исходный репозиторий не коммитится; обычные commit/push разрешены только в двух lab repo.

## Quickstart

Нужны Docker Linux ARM64/AMD64, JDK25, Git/curl/jq/openssl/make/Python3/lsof и pinned kind0.33.0/Helm3.20.2/kubectl1.37.0. Wrapper9.9.3, Boot4.1.3/Cloud2025.1.4; checksums, BOM/locks и инфраструктурные digest — [versions](docs/versions.md), [versions.env](versions.env). Не заменять версии на latest. Verifier включён.

```bash
cd /Users/antonseverda/IdeaProjects/production-config-lab
export JAVA_HOME="$HOME/.gradle/jdks/eclipse_adoptium-25-aarch64-os_x.2/jdk-25.0.4.1+1/Contents/Home"
export GRADLE_USER_HOME="$PWD/.lab/phase-01/gradle-home"
make preflight
make bootstrap
RUN_ID=my-smoke make verify
make ports  # отдельный терминал, до Ctrl+C
```

JAVA_HOME выше — найденный JDK этого компьютера; на другой машине выбрать свой JDK25. Проверка исходников: `./gradlew --no-daemon --console=plain clean test bootJar integrationTest` (Docker нужен для временных Testcontainers). Свежий прогон10: 81 JUnit,0 failures/errors/skips. Текущий host M4 Pro14CPU/24GB, Docker14CPU/11.53GiB; существующий kind двухузловой. Preflight минимум4CPU/5GiB — технический lower bound, не доказанный бюджет полной нагрузки; воспроизводимый профиль измерен на указанном hardware. Для нового Docker ≥12GiB выбирается двухузловой kind, ниже — single node; пустой setup этого пути NOT RUN.

Bootstrap использует только dedicated `.lab/config-lab/kubeconfig`/`kind-config-lab`, проверяет fingerprint, устанавливает core infra/config/monitoring, возвращает baseline и запускает smoke. Повторный bootstrap сохраняет DB/PVC/Git history. Не выполнять его между кейсами. Создание пустого кластера и destructive teardown текущей приёмкой не подтверждены.

## Git и credentials

| Источник | Live clone | Runtime reader |
|---|---|---|
| [production-config-gitops](https://github.com/Sheventon/production-config-gitops) | `.lab/repos/gitops-demo` | Argo CD, public HTTPS, main |
| [production-config-properties](https://github.com/Sheventon/production-config-properties) | `.lab/repos/config-demo` | Config Server/JGit, public HTTPS, main |

Для host push сохранить fine-grained PAT Contents read/write только этих repo в `.lab/config-lab/credentials/github-token`, mode600. Bootstrap настраивает repo-local credential helper; обычный `git -C .lab/repos/gitops-demo push origin main` использует его. PAT не передаётся runtime/Kubernetes и не входит в URL. Не запускать helper вручную (stdout — закрытый Git credential protocol). `repo-seeds` нужны bootstrap; на сцене редактировать live clones.

| URL/подключение | Login / локальный файл пароля |
|---|---|
| [Grafana](http://127.0.0.1:13000) | local anonymous Viewer; admin / `.lab/config-lab/credentials/grafana-admin` |
| [Argo CD](https://127.0.0.1:18443) | admin / `.lab/config-lab/credentials/argo-admin`; источник Secret argocd-initial-admin-secret |
| [Prometheus](http://127.0.0.1:19090), [Alertmanager](http://127.0.0.1:19093) | localhost UI без login; внешние notifications не настроены |
| [Business](http://127.0.0.1:18080/actuator/health), [Config Server](http://127.0.0.1:18888/actuator/health) | mutation требует Bearer из `.lab/config-lab/credentials/operator-api` |
| PostgreSQL `127.0.0.1:15432`, DB/user `configlab` | `.lab/config-lab/credentials/business-db`; superuser postgres — файл `postgres` |
| RabbitMQ `rabbitmq.platform.svc:5672`, vhost `/`, user `configbus` | файл `rabbit-bus`; отдельного Management UI нет |

Файлы credentials600 и `.lab` исключены из Git. Читать нужный пароль локально, не показывать на проекторе и не копировать в отчёт/argv/history. Operator curl config создаётся в [runbook](docs/demo-runbook.md). PostgreSQL forward отдельный, не входит в make ports:

```bash
kubectl --kubeconfig .lab/config-lab/kubeconfig --context kind-config-lab \
  -n platform port-forward --address 127.0.0.1 svc/postgres 15432:5432
```

Все host ports только loopback. Argo self-signed certificate подтверждает сам пользователь. Management endpoints не открывать в интернет. Интеграции: PostgreSQL16.13, RabbitMQ4.2.5, WireMock3.13.2, Argo chart10.20.2; Prometheus3.11.2, Grafana13.3.2, KSM2.20.0, Alertmanager0.35.1, pinned digest в versions.env.

## Показ и управление

`make demo-orders` включает Kubernetes CronJob для фонового демо-трафика. Раз в минуту он отправляет пять обычных POST /api/orders с категориями BOOKS, ELECTRONICS и HOME. `make demo-orders-pause` приостанавливает следующие запуски и дожидается завершения текущего. `case3-prepare` и `reset` автоматически ставят генератор на паузу для сверки числа заказов. После показа `make demo-orders` включает его снова.

[Runbook30–40мин](docs/demo-runbook.md) содержит точные IDE edit→diff/commit/push и protected PUT, отдельные Git push/Bus Refresh, recovery и fallback. [CODE_MAP](docs/CODE_MAP.md) — реальные3–7 файлов каждого кейса. [Метрики](docs/metrics.md) — определения/PromQL.

```bash
RUN_ID=my-heap make case1-prepare
RUN_ID=my-heap CASE=1 RATE=8 DURATION=4m make load
RUN_ID=my-heap make case1-change
RUN_ID=my-heap make case1-verify
RUN_ID=my-heap make case1-rollback
RUN_ID=my-heap CASE=1 make load-wait

RUN_ID=my-config make case2-prepare
RUN_ID=my-config CASE=2 RATE=4 DURATION=4m make load
RUN_ID=my-config make case2-fault
RUN_ID=my-config make case2-change  # commit/push; running snapshot прежний
RUN_ID=my-config make case2-refresh
RUN_ID=my-config make case2-verify
RUN_ID=my-config make case2-fault-off
RUN_ID=my-config make case2-rollback
RUN_ID=my-config CASE=2 make load-wait

RUN_ID=my-flags RATE=80 DURATION=180s SEED_ROWS=1500000 make case3-e2e
```

Case3 ручной путь — case3-prepare/load/window, protected PUT false/true и observe/mark/verify, затем case3-results. Один профиль RATE80/pool4/batch1000/100ms на ON/OFF/ON. Prepare добавляет bounded backlog, старые данные не удаляет; seed исключён из HTTP committed counter. Миллионы orders нужны только для наглядного SQL contention в case3, для1/2 не требуются. Результат зависит от hardware/backlog; недостаточный эффект возвращает nonzero, thresholds не ослаблять. UNKNOWN202 case2 — отдельный outcome, не успех внешнего API и не HTTP technical error.

```bash
make help
make load-stop                       # только owned k6 Job, evidence остаётся
RUN_ID=my-reset make reset            # baseline без seed/удаления данных/revision rollback
RUN_ID=my-core make e2e               # готовый stand, три cases + reset; без build/install
RUN_ID=my-metrics make monitoring-verify
# destructive: удаляет только проверенный dedicated cluster/PVC; не обычный reset
make teardown CONFIRM=config-lab
```

Для каждого независимого прогона новый RUN_ID; e2e≤25символов, reset≤30, case helpers≤40. Core E2E не включает Watcher. Ports supervisors переживают замену Service Pod и не завершают чужие listeners. Reports: `artifacts/<RUN_ID>/caseN/{load-report,verification}.json`, raw state/metrics/SQL/journal/timelines. `loadCompleted` отдельно от `comparisonComplete`. Reset сохраняет artifacts и все orders; дисковый бюджет растёт.

[Overview](http://127.0.0.1:13000/d/lab-overview?kiosk), [GitOps](http://127.0.0.1:13000/d/lab-gitops?kiosk), [Config](http://127.0.0.1:13000/d/lab-config?kiosk), [Flags/jobs](http://127.0.0.1:13000/d/lab-flags?kiosk) provisioned as code. Prometheus emptyDir теряет историю при replacement, Grafana PVC сохраняет annotations. Не перезапускать monitoring между кейсами. [Ограничения](docs/limitations.md), [troubleshooting](docs/troubleshooting.md), [прогресс](docs/PROGRESS.md), [архитектура](docs/ARCHITECTURE.md), [ТЗ](docs/SPECIFICATION.md).


Этап10 выявил stale Service tunnel после удаления Pod: kubectl оставался жив до первого запроса, operator curl получил Empty reply. Исправление ports.sh — safe health GET каждые3s, bounded2s request, recovery после двух ошибок (initial grace15s), затем новый owned forward. Startup проверяет не только TCP/владельца, но и реальный health HTTP. Для Argo health используется существующий self-signed TLS только через доверенный localhost tunnel; browser warning автоматически не обходится. Короткий race вокруг replacement всё ещё возможен: прежде повторного PUT проверить authoritative state; повтор boolean PUT идемпотентен. UI forward errors отделяются от k6 через Service DNS. Новая regression и повтор runtime сохраняются в artifacts/v3-phase10.
