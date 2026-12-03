#!/usr/bin/env bash
# Real PostgreSQL regression. All fixture writes are session-local temporary tables.
source "$(dirname "$0")/../lib/lab.sh"
bind_lab
[[ "${RUN_ID:-}" =~ ^[a-z0-9-]{1,40}$ ]] || fail 'Set RUN_ID'
out="$ROOT/artifacts/$RUN_ID/reconcile"
mkdir -p "$out"
query="$ROOT/scripts/case3/reconcile.sql"
{
  cat <<'SQL'
BEGIN;
CREATE TEMP TABLE orders (LIKE public.orders INCLUDING DEFAULTS);
CREATE TEMP TABLE sales_summary (LIKE public.sales_summary INCLUDING DEFAULTS);
DO $$ BEGIN
  IF (SELECT relnamespace FROM pg_class WHERE oid='orders'::regclass) <> pg_my_temp_schema()
     OR (SELECT relnamespace FROM pg_class WHERE oid='sales_summary'::regclass) <> pg_my_temp_schema() THEN
    RAISE EXCEPTION 'Fixture must use private temporary tables';
  END IF;
END $$;
SQL
  cat "$query"
  cat <<'SQL'
INSERT INTO orders VALUES(gen_random_uuid(),'HOME',1,100,TIMESTAMPTZ '2026-12-03 12:00+00',false);
SQL
  cat "$query"
  cat <<'SQL'
INSERT INTO orders VALUES(gen_random_uuid(),'BOOKS',1,200,TIMESTAMPTZ '2026-12-03 00:30+03',true);
INSERT INTO sales_summary VALUES(DATE '2026-12-02','BOOKS',1,200);
SQL
  cat "$query"
  printf '%s\n' 'UPDATE sales_summary SET sum_amount_minor=201;'
  cat "$query"
  printf '%s\n' 'UPDATE sales_summary SET sum_amount_minor=200, order_count=2;'
  cat "$query"
  cat <<'SQL'
UPDATE sales_summary SET order_count=1;
INSERT INTO sales_summary VALUES(DATE '2026-12-02','ELECTRONICS',0,0);
SQL
  cat "$query"
  printf '%s\n' 'ROLLBACK;'
} | kube -n platform exec -i postgres-0 -- psql -X -U configlab -d configlab -qAt -v ON_ERROR_STOP=1 >"$out/cases.ndjson"
python3 - "$out" <<'PY'
from pathlib import Path
import json,sys
p=Path(sys.argv[1]);rows=[json.loads(line) for line in (p/'cases.ndjson').read_text().splitlines()]
expected=[(0,0,0,0),(1,0,1,0),(2,1,1,0),(2,1,1,1),(2,1,1,1),(2,1,1,1)]
assert [tuple(x[k] for k in ['orders','processed','pending','driftGroups']) for x in rows]==expected,rows
(p/'verification.json').write_text(json.dumps({'status':'PASS','cases':['empty','pending-only group','UTC processed and pending','wrong amount','wrong count','extra summary group'],'persistentFixtureWrites':False,'statementTimeout':'8s'},indent=2))
print('PASS: six real PostgreSQL reconciliation cases; temporary transaction rolled back')
PY
