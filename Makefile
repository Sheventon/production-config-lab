.PHONY: preflight bootstrap verify ports
preflight:
	@./scripts/preflight.sh

bootstrap:
	@./scripts/bootstrap.sh

verify:
	@./scripts/verify.sh

ports:
	@./scripts/ports.sh

.PHONY: case1-prepare case1-change case1-verify case1-rollback load load-wait load-stop
case1-prepare case1-change case1-verify case1-rollback:
	@./scripts/case1/rollout.sh $(@:case1-%=%)

load load-wait load-stop:
	@./scripts/load.sh $(patsubst load, start,$(patsubst load-%,%,$@))

.PHONY: case2-prepare case2-fault case2-change case2-refresh case2-verify case2-fault-off case2-rollback case2-invalid case2-recovery case2-e2e
case2-prepare case2-fault case2-change case2-refresh case2-verify case2-fault-off case2-rollback case2-invalid case2-recovery case2-e2e:
	@./scripts/case2/run.sh $(@:case2-%=%)

.PHONY: case1-observe case1-mark
case1-observe:
	@./scripts/case1/manual.sh observe
case1-mark:
	@./scripts/case1/manual.sh mark

.PHONY: case2-mark case2-auto
case2-mark:
	@./scripts/case2/manual.sh mark
case2-auto:
	@./scripts/case2/manual.sh auto

.PHONY: case3-prepare case3-disable case3-enable case3-verify case3-rollback case3-window case3-results case3-e2e
case3-prepare case3-disable case3-enable case3-verify case3-rollback case3-window case3-results case3-e2e:
	@./scripts/case3/run.sh $(@:case3-%=%)

.PHONY: monitoring-install monitoring-verify
monitoring-install:
	./scripts/monitoring/install.sh
monitoring-verify:
	./scripts/monitoring/check.py $(RUN_ID)

.PHONY: observe mark reset e2e teardown demo-orders demo-orders-pause
demo-orders:
	@bash ./scripts/demo-orders.sh start
demo-orders-pause:
	@bash ./scripts/demo-orders.sh pause
observe mark:
	@./scripts/manual.sh $@
reset:
	@./scripts/reset.sh
e2e:
	@./scripts/e2e.sh
teardown:
	@./scripts/teardown.sh
.PHONY: help
help:
	@echo 'preflight bootstrap verify ports | load CASE=1..3 RATE= DURATION= RUN_ID= | load-stop | load-wait'
	@echo 'case1-prepare/change/verify/rollback | case2-prepare/fault/change/refresh/verify/fault-off/rollback/invalid/recovery | case2-auto'
	@echo 'case3-prepare/disable/enable/verify ENABLED=true|false/rollback | case3-window PHASE= | case3-results'
	@echo 'observe/mark CASE=1..3 EVENT= | reset RUN_ID= | e2e RUN_ID= | teardown CONFIRM=config-lab'
	@echo 'demo-orders | demo-orders-pause'
