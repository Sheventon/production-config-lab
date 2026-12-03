.DEFAULT_GOAL := help
.PHONY: help up release demo e2e reset down test
help:
	@echo 'make up            - start/reconcile local lab (no build, push or reset)'
	@echo 'make release       - tests, build, local Registry publish, GitOps promotion'
	@echo 'make demo CASE=1   - interactive demo (CASE=1,2,3)'
	@echo 'make e2e           - automated acceptance scenarios'
	@echo 'make reset         - explicitly restore demo baseline (preserve data)'
	@echo 'make down          - pause local kind nodes and access (preserve data)'
	@echo 'make test          - unit/integration and script tests'

up release demo e2e reset down:
	@./scripts/lab-command.sh $@

test:
	@python3 -m unittest discover -s scripts/tests -p 'test_*.py'
	@./gradlew --no-daemon --console=plain test :apps:demo-app:integrationTest
