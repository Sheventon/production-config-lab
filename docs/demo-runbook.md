# Репетиция трёх core кейсов · 30–40 минут

Команды выполняются из `/Users/antonseverda/IdeaProjects/production-config-lab`. Один заранее запущенный prod stand, один business image и две JVM. Между кейсами не запускать bootstrap/build/install и не менять профиль. Watcher и e2e-extra исключены пользователем; пятый dashboard только INACTIVE.

## До выхода на сцену

1. JDK25, Docker, pinned kind/Helm/kubectl из `versions.env`; `make preflight`, `make bootstrap`, `RUN_ID=<fresh> make verify`. Bootstrap повторно использует dedicated config-lab и сохраняет данные. Пустой кластер отдельно не проверен.
2. В отдельном терминале `make ports`. Открыть [Overview](http://127.0.0.1:13000/d/lab-overview?kiosk&from=now-15m&to=now&refresh=5s), [Argo](https://127.0.0.1:18443). Для Argo self-signed certificate решение браузера принимает пользователь. Проверить две Ready JVM, prod, baseline heap256/limit512Mi, policy4s/2, flagON.
3. Открыть реальные файлы [CODE_MAP](CODE_MAP.md) в IDE, отдельные окна live clones `.lab/repos/gitops-demo` и `.lab/repos/config-demo`. Проверить clean main и актуальный origin; commit/push обычный, без force. PAT остаётся на host, чтение runtime публичное.
4. Подготовить protected curl config по команде case3 ниже. Credential files не показывать на проекторе. Доступы/порты — [README](../README.md). Проверить свободное место: каждый case3-prepare добавляет до1.5m синтетических строк, reset их сохраняет.
5. Свежие RUN_ID для каждого кейса. `make monitoring-verify RUN_ID=<fresh>` требует реальный sample traffic всех типов за последние минуты; без orders/status p95 может быть No data, это не успех/ноль.

## Порядок рассказа

| Минуты | Действие и проверяемый результат |
|---|---|
| 0–4 | Overview, два Pod, три owner: GitOps startup / Config repo runtime policy / DB operational flag. Указать образ и фактические UID/JVM starts. |
| 4–13 | Case1: live YAML, обычный commit/push, Argo polling, heap247.5→494.94MiB фактически, limit512Mi→1Gi. Два новых UID при том же imageID. Git rollback; k6 всё время через Service. |
| 13–24 | Case2: immutable snapshot/Feign path, fault6000ms, policy4s/2. Git push отдельно — policy прежняя. Bus Refresh отдельно —1s/1 на тех же JVM, ответ202 UNKNOWN. Показать две annotations, journal/actual duration. Fault-off и новый revision rollback. |
| 24–34 | Case3: cache/job/SQL, bounded prepare заранее, реальные POST orders RATE80. Окна ON/OFF/ON с теми же pool4/batch1000/100ms. OFF/drain сохраняет backlog, orders commit; ON возобновляет. Показать измеренные p95/CPU/pool, не обещать эффект до results. |
| 34–40 | Reset, baseline, continuity и ограничения. Вопросы аудитории; сохранить замечания human review. |

Нагрузка каждого кейса bounded4m/4m/3m; запускайте её непосредственно перед действием, а исходники объясняйте до запуска. Нагрузка непрерывна через change/rollback внутри каждого сценария. Между разными endpoint-профилями есть явный stop/wait и новый run, общего непрерывного mixed-load теста не заявляется. Case3 prepare выполнить перед его измерением: лишние пояснения во время ON могут исчерпать backlog. Для повторения после reset нужны новые RUN_ID; seed только prepare.

## Команды нагрузки и наблюдения

`make load CASE=1|2|3 RATE=... DURATION=... RUN_ID=...` запускает k6 в Job через Service DNS; `make load-wait CASE=N` собирает summary, `make load-stop` останавливает только зарегистрированный owned Job и сохраняет evidence. Interrupted load не считается полным сравнением. Case1 RATE8/240s, case2 RATE4/240s (VU100/128), case3 RATE80/180s (VU64/128). Bounds проверяются скриптами; DURATION принимает s/m. Case3 максимум30000 offered iterations на run. Параметры не менять внутри ON/OFF/ON.

`make observe CASE=N EVENT=...` запускается до действия, `make mark` — после ack во втором терминале с тем же CASE/RUN_ID. Expected set сохраняется. Manual T0 — marker, ack lag неизвестен; T2/T3 берутся из настоящих samples, могут предшествовать marker. Не выдавать marker-relative время за точный ack-to-apply. Case3 дополнительно T4 drain. Observers bounded120s до marker: не запускать их перед длинным GUI объяснением.

### Case1 · редактор → Git → Argo

```bash
export RUN_ID=my-case1 CASE=1
make case1-prepare
make load RATE=8 DURATION=4m
make observe EVENT=change
# observer оставьте в терминале; далее второй терминал с тем же RUN_ID/CASE:
```

В IDE открыть `/Users/antonseverda/IdeaProjects/production-config-lab/.lab/repos/gitops-demo`:
`overlays/prod/kustomization.yaml` JAVA_TOOL_OPTIONS -Xmx256m→-Xmx512m и `base/deployment.yaml` memory limit512Mi→1Gi. Остальные settings не менять.

```bash
export RUN_ID=my-case1 CASE=1
git -C .lab/repos/gitops-demo diff --check
git -C .lab/repos/gitops-demo diff
git -C .lab/repos/gitops-demo add overlays/prod/kustomization.yaml base/deployment.yaml
git -C .lab/repos/gitops-demo -c user.name=config-lab -c user.email=config-lab@example.invalid commit -m 'Manual: increase heap'
git -C .lab/repos/gitops-demo push origin main
make mark
# дождаться observer, открыть Argo18443/Grafana lab-gitops
make case1-verify
make case1-rollback
make load-wait
```

Для ручного rollback вместо case1-rollback: `make observe EVENT=rollback` в первом терминале; во втором `git -C .lab/repos/gitops-demo -c user.name=config-lab -c user.email=config-lab@example.invalid revert --no-edit <SHA-change>`, `git ... push origin main`, `make mark`. Observer проверяет тот же baseline tree и actual rollout. Автоматический case1-change делает тот же двухфайловый diff. До mark120s, rollout bounded; T0 manual marker после ack с неизвестным lag, latency от реального ack NOT RUN, не выдавать marker-relative latency за точную propagation.

### Case2 · Git push отдельно от Bus Refresh

```bash
export RUN_ID=my-case2 CASE=2
make case2-prepare
make load RATE=4 DURATION=4m
make case2-fault
make observe
# второй терминал: edit live .lab/repos/config-demo/production-config-demo-prod.yml
```

В IDE увеличить текущую revision на1, read-timeout4s→1s, max-attempts2→1. Не использовать зафиксированное устаревшее значение revision.

```bash
export RUN_ID=my-case2 CASE=2
git -C .lab/repos/config-demo diff --check
git -C .lab/repos/config-demo diff
git -C .lab/repos/config-demo add production-config-demo-prod.yml
git -C .lab/repos/config-demo -c user.name=config-lab -c user.email=config-lab@example.invalid commit -m 'Manual: bounded status policy'
git -C .lab/repos/config-demo push origin main
make mark
# До refresh обе JVM сохраняют прежний effective snapshot.
make case2-refresh
make case2-verify
make case2-fault-off
make case2-rollback
make load-wait
```

Дополнительно: `make case2-invalid` сохраняет LKG и делает valid correction; `make case2-recovery` публикует новую baseline revision, доказывает неизменность до Refresh и targeted delivery обеим JVM. Эти действия выполняются после baseline prepare и отдельно от основных fault окон. Native Bus, не собственный controller. Git push timestamp — ack; Bus timestamp у старого helper — начало HTTP request (receipt хранит HTTP204), не выдуманный ack. UI annotations и events.ndjson различают оба момента. Manual marker требует observer до edit и сохраняет неизвестный lag.

Для одноразового автоматического прогона того же изменения запустите `make case2-auto` после prepare/load/fault вместо `make observe`. Сделайте обычный commit и push из рабочего config clone в другом терминале. В течение двух минут локальный наблюдатель проверяет GitHub main с интервалом 5 с, сверяет SHA с чистым рабочим клоном и ожидает изменение только status policy YAML. Он отмечает момент, когда увидел новый SHA, вызывает тот же защищённый Bus Refresh и проверяет результат на обеих JVM. После `Automatic Case 2 refresh verified on both JVMs` выполните fault-off, rollback и load-wait.

### Case3 · protected PUT и независимый poll

```bash
export RUN_ID=my-case3 CASE=3
make case3-prepare SEED_ROWS=1500000
make load RATE=80 DURATION=3m
make case3-window PHASE=on-before
make observe EVENT=disable
```

Во втором терминале выполнить реальный PUT, затем mark. Для curl создайте приватный config в .lab; token не попадает в argv/history/отчёты:

```bash
export RUN_ID=my-case3 CASE=3
umask 077
python3 - <<'PY'
from pathlib import Path
p=Path('.lab/config-lab/credentials')
(p/'manual-operator-curl').write_text('header = "Authorization: Bearer '+(p/'operator-api').read_text().strip()+'"\n')
PY
curl -q --noproxy '*' --fail --silent --show-error --max-time 10 \
  --config .lab/config-lab/credentials/manual-operator-curl \
  -H 'Content-Type: application/json' -X PUT --data '{"enabled":false}' \
  http://127.0.0.1:18080/internal/admin/flags/report-generation-enabled
make mark EVENT=disable
# дождаться observer OFF+drain, далее:
make case3-verify ENABLED=false
make case3-window PHASE=off
make observe EVENT=enable
```

Второй терминал: тот же curl с `{"enabled":true}`, затем `make mark EVENT=enable`. После observer:

```bash
make case3-verify ENABLED=true
make case3-window PHASE=on-after
make case3-rollback
make case3-results
```

Альтернатива curl — существующий `http/case3-flags.http` с private IDE env. Automation disable/enable вызывает тот же PUT. Observer фиксирует expected Pod set до action, pre-marker samples, authoritative flag/revision, T2/T3 и OFF drain T4. Marker lag неизвестен; записан явно. Нельзя подменять missing samples успехом или уменьшать expected set. Pool4/batch1000/100ms и offered rate не меняются между окнами; no Spring refresh. Seed только в case3-prepare, cap2million/chunks100k; rollback/reset никогда не seed и не удаляют orders. results проверяет реальные commits/SQL/pool/CPU, возвращает nonzero при недостаточном измеренном эффекте. Это сигнал к отдельной калибровке, не к снижению threshold во время сравнения.

### Reset, E2E, teardown

`make reset RUN_ID=my-reset` останавливает owned load, через GitOps восстанавливает heap256m/limit512Mi, через новый config commit/revision при необходимости и native Bus восстанавливает4s/2, сбрасывает WireMock mappings, включает flag через API. Revision не откатывается. Backlog/orders/summary/PVC/evidence сохранены; попытки reset записываются отдельно. Неожиданные dirty/ahead repo, работающий чужой Job или context mismatch — nonzero. Ошибка старого k6 не скрывается: лог остаётся, reset может восстановить baseline после подтверждённой остановки.

`make e2e RUN_ID=my-core` последовательно выполняет reset→case1→case2→case3→reset, тот же business image, без build/install/profile switch. Images/UID/restarts проверяются на границах. Case2 включает invalid/recovery/outage; case3 проверяет contention. Ошибка останавливает сценарий, baseline при необходимости вернуть явным reset. `make bootstrap` отдельно завершает все core компоненты и вызывает baseline reset+smoke; это не команда между кейсами.

`make teardown CONFIRM=config-lab` действительно удаляет cluster/PVC и требует точное подтверждение; не запускать для reset. Host artifacts/clones/credentials остаются. Без CONFIRM команда отказывает до обращения к Docker. Положительный destructive teardown в приёмке сохранённого стенда NOT RUN.



## Recovery и подлинный fallback

Если Git push не прошёл, остановиться до refresh/mark, проверить clean/main/origin и PAT600; не force push. Если push прошёл, а control script упал, сначала прочитать сохранённый Git SHA и per-Pod state, затем `caseN-verify` или `make reset RUN_ID=<fresh>`. HTTP204 Bus означает приём запроса, effective policy проверяется отдельно. Для recovery case2 — `case2-recovery`; invalid/LKG проверяется отдельной `case2-invalid` с valid correction. При unavailable Config Server running LKG остаётся, cold startup required import может завершиться ошибкой.

При failed contention threshold сохранить FAIL, не менять limits во время сравнения. Новую калибровку согласовать и прогнать отдельным RUN_ID. При неожиданной замене Pod в case2/3 comparison failed/inconclusive; не уменьшать expected set. При stale flag sync cache OFF, shared DB outage может также заблокировать orders/admin API.

При падении UI `make ports` переподключает Service forwards; чужие listeners не завершает. PostgreSQL15432 отдельный forward (README). При недоступности Grafana action timeline остаётся в `annotation-timeline.ndjson`; это fallback chronology, не Grafana chart. Prometheus emptyDir теряет samples при replacement, Grafana PVC сохраняет annotations. Genuine fallback — открыть конкретный сохранённый `artifacts/<run-id>/caseN/verification.json`, `load-report.json`, timing/state/journal и реальный screenshot с его датой. Не выдавать replay за текущий runtime. Новая evidence этапа10 — [результаты](results.md), полный индекс `artifacts/v3-phase10/verification.json`.

## Оставшийся human gate

Агент не подтверждает публичную понятность кодом или E2E. Докладчик с Junior проходит три коротких маршрута CODE_MAP и live edits выше, затем четыре dashboards1920×1080. В ответе записать: какие файлы/графики непонятны, видны ли per-Pod legends и отдельные push/refresh markers, укладывается ли рассказ в30–40мин. До конкретного feedback AC27/28/29/32 BLOCKED. Текущий GUI доступ к редактору завершился таймаутом; CLI Git/curl проверяются отдельно. Список вопросов — `artifacts/v3-phase10/review/readability.md`.


Этап10 выявил stale Service tunnel после удаления Pod: kubectl оставался жив до первого запроса, operator curl получил Empty reply. Исправление ports.sh — safe health GET каждые3s, bounded2s request, recovery после двух ошибок (initial grace15s), затем новый owned forward. Startup проверяет не только TCP/владельца, но и реальный health HTTP. Для Argo health используется существующий self-signed TLS только через доверенный localhost tunnel; browser warning автоматически не обходится. Короткий race вокруг replacement всё ещё возможен: прежде повторного PUT проверить authoritative state; повтор boolean PUT идемпотентен. UI forward errors отделяются от k6 через Service DNS. Новая regression и повтор runtime сохраняются в artifacts/v3-phase10.
