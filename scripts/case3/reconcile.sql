SET statement_timeout = '8s';

-- Reuse the small grouped result, scanning the retained order history only once.
WITH grouped AS MATERIALIZED (
    SELECT (created_at AT TIME ZONE 'UTC')::date AS day, category,
           count(*) AS total,
           count(*) FILTER (WHERE report_processed) AS processed,
           sum(amount_minor) FILTER (WHERE report_processed) AS amount
    FROM orders
    GROUP BY 1, 2
), expected AS (
    SELECT day, category, processed AS n, amount FROM grouped WHERE processed > 0
), drift AS (
    SELECT count(*) AS n FROM expected e FULL JOIN sales_summary s USING (day, category)
    WHERE e.n IS DISTINCT FROM s.order_count OR e.amount IS DISTINCT FROM s.sum_amount_minor
)
SELECT json_build_object(
    'orders', coalesce(sum(total), 0),
    'processed', coalesce(sum(processed), 0),
    'pending', coalesce(sum(total - processed), 0),
    'driftGroups', (SELECT n FROM drift)
) FROM grouped;
