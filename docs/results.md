# Измеренные результаты этапа 06

> **Действующая редакция: local registry & demo runner.** См. [LOCAL_SIMPLIFICATION.md](LOCAL_SIMPLIFICATION.md), [demo-runbook.md](demo-runbook.md) и корневой Makefile. Старые команды, bootstrap с build/seed/reset, kind load и пятый watcher-dashboard относятся к предыдущей редакции. Действующий интерфейс: up/release/demo/e2e/reset/down/test; четыре компактных dashboard, без watcher. Сохранены бизнес-инварианты и реальные E2E; исторические PASS не доказывают эту редакцию. Проверки на целевом кластере — NOT RUN до нового прогона.


2 декабря 2026, существующий ARM64 kind config-lab. Один business image, один Deployment, две реплики. Business imageID `sha256:0d8adcb435d87fe8fa350b2f320c84a2252c79127af7aebd001d0106611490b1`. Docker сообщает 14 CPU и 12 375 146 496 bytes RAM. PostgreSQL limit 1 CPU/512Mi, приложение limit 1 CPU/512Mi и heap 256m на JVM. GA/BOM/Wrapper версии не менялись.

До сравнения в GitOps зафиксированы Hikari max 4 на JVM, batch 1000, fixed delay 100ms, один batch на JVM; poll 3s, stale 15s. Подготовка bounded SQL добавила 1 500 000 синтетических orders, отдельно от HTTP committed counter. Во время ON→OFF→ON менялся только DB boolean через protected PUT. Seed, image build/deployment и подготовительный OFF находятся вне сравнительных окон.

Формальный прогон `artifacts/phase06-case3/case3/verification.json`: RATE=80, DURATION=180s, preallocated/max VUs=64/128, три окна около 20s. 14 401 request, все 201/CREATED и проверки body успешны, 0 dropped iterations/HTTP errors. Прирост rows PostgreSQL точно равен числу committed HTTP orders. Prometheus samples подтверждают HTTP commits на обоих Pod.

| Показатель | ON до | OFF | ON после |
|---|---:|---:|---:|
| HTTP order p95, ms | 27,10 | 3,21 | 47,79 |
| Achieved RPS в окне | 80,01 | 80,01 | 80,04 |
| PostgreSQL CPU, среднее число ядер | 0,376 | 0,167 | 0,406 |
| Processed rows/s, Pod A | 7304 | 0 | 7042 |
| Processed rows/s, Pod B | 7304 | 0 | 6884 |
| Средний pool acquire, Pod A, ms | 0,160 | 0,003 | 1,158 |
| Средний pool acquire, Pod B, ms | 0,103 | 0,004 | 2,635 |
| Максимальный observed cache age, s | 2,920 | 2,961 | 2,953 |

Pool pending в samples с scrape interval 5s равен 0, краткие ожидания между scrape этим не исключены. Batch ERROR counters равны 0. PostgreSQL CPU получен из настоящих CRI cumulative CPU counters существующего postgres container, исходные samples/time/containerId сохранены. Это artifact measurement, не подставленная Prometheus series.

OFF: T3=2,622s от API ack, T4 drain=2,713s. После T4 started/rows не менялись, in-flight=0 на обеих JVM несколько тиков и всё OFF окно. Pending backlog вырос 1 100 119→1 102 570 после drain, processed остался 1 916 408. Новые orders продолжали commit. ON: обе JVM возобновили обработку с прежними настройками. В конце полного load обработаны все 3 028 809 orders, pending=0, driftGroups=0 по полной UTC day/category count/sum сверке. Данные первого calibration run тоже сохранены и учтены один раз.

Во всех измеряемых интервалах сохранены два исходных UID, JVM start, imageID, status revision и refresh generation. Spring refresh для переключения флага не вызывался. Пауза не отменяет уже допущенную транзакцию, отчёт T4 учитывает её завершение.

Предварительная калибровка `phase06-calibration-a` показала 7,74→3,95→6,22ms. Её итоговый functional report FAIL из-за неправильного сравнения backlog с pre-OFF точкой, допускающей ещё завершение старых batches. Проверка исправлена на post-T4 SQL snapshot, формальный прогон повторён с теми же settings. Исходные данные не удалялись. Заранее установленная локальная цель наглядности — OFF p95 минимум на 15% ниже обоих ON окон; формальный прогон её выполнил. Это не production SLO.

Ограничения: короткие локальные окна, меняющийся естественный backlog и cache/IO состояние, заметная разница между ON окнами, отсутствие универсальной гарантии улучшения latency. Нельзя переносить эти числа на production. На новом компьютере нужна предварительная калибровка вне сравнения. Готовность реальных Grafana panels/visual review и полная репетиция трёх кейсов пока NOT RUN.

## Этап 08 · 2 декабря 2026

Существующий kind/ARM64, тот же business imageID/UID/JVM start. Prometheus/Grafana/KSM/Alertmanager и native infra metrics реально запущены. 8-minute monitoring sample:2 iterations/s, 3 HTTP действия/iteration (work/order/status), 2883 HTTP, 100% checks,0 HTTP failures/drops. Изменение policy и OFF/ON дают настоящие timeline annotations и samples, screenshots не иллюстрации. Дополнительный 120s sample нужен для final view/API checks. Нагрузка существенно ниже калибровочного case3 RATE80; наглядность contention этим прогоном не доказывается.

Actual alert: Rabbit application остановлен без удаления Pod/data; KSM readiness запустил LabRabbitUnavailable. Alertmanager получил1firing и1resolved; faultAt1796234538.570403, firingObservedAt1796234592.190575, recoveryAction1796234593.763614. Default readiness period и rule for входят в observed lag; это не SLA. Rabbit и ConfigServer readiness восстановлены. Нет внешних notifications, используется реальный lab receiver/UI/API.

Config baseline revision28 после нового Git rollback, flag true revision15; обе JVM прежние. Источники/actual metrics/raw state, dashboard responses и screenshots: artifacts/v3-phase08. Полная публичная репетиция 1→2→3 ещё NOT RUN. GC count/sum реальны, histogram/GCp95 отсутствуют; pool histogram p95 является bucket approximation. Prometheus history ephemeral; Grafana annotations persist на PVC.

## Этап09 · 2–3 декабря2026

На прежнем ARM64 kind, том же imageID0d8adcb выполнен core E2E p09-core2 с reset до/после, затем direct Git/curl routes. Case1 auto1920 requests/240s, direct1921/240s, обе low-load RATE8 с0errors/drops, all expected UID generations получили реальные k6 ответы. Case2 direct721requests/180s:493KNOWN,228UNKNOWN,0technicalerrors/drops; under-fault p95≈8118→1010ms, actual attempts/journal и immutable policy checks. Bus и Git timestamps отдельны.

Case3 auto RATE80:14400HTTP orders, p95 ON/OFF/ON34.163→18.527→33.566ms; direct14401,67.584→14.956→41.296ms. Реальная aggregation/pool/DB CPU evidence сохранена, limits не менялись в сравнении. Retry600k seed добавлен к retained backlog failed observer run; отдельный seed ledger, без потери/удаления данных. Полные raw numbers/windows/flag/cache/identity/SQL в artifacts/p09-core2-c3 и p09-fixed-c3.

GUI editor route BLOCKED из-за отказа ScreenCaptureKit; CLI path и .http/curl mechanism проверены, IDE GUI не выдумывается. 09 не заменяет публичную репетицию10. Positive teardown и empty-cluster bootstrap NOT RUN; повторный bootstrap33request smoke PASS. Временные observer failure/timeout и первоначальный reset-owner failure retained, corrected evidence явно отделена.
