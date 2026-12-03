package com.example.configdemo.report;

import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import java.util.stream.IntStream;

import com.example.configdemo.config.ReportPolicy;
import org.springframework.stereotype.Service;

@Service
public class ReportService {

    record Row(int id, String label) {}
    record Report(int requestedLimit, int effectiveLimit, int returnedCount, long revision, List<Row> rows) {}

    private final ReportPolicy policy;

    private final JdbcClient jdbc;
    private final int batchSize;

    ReportService(ReportPolicy policy, JdbcClient jdbc, @Value("${demo.jobs.batch-size:200}") int batchSize) {
        if (batchSize < 1 || batchSize > 1000) throw new IllegalArgumentException("Batch size must be in 1..1000");
        this.policy = policy;
        this.jdbc = jdbc;
        this.batchSize = batchSize;
    }

    @Transactional(timeout = 5, isolation = Isolation.READ_COMMITTED)
    public int generateNextBatch() {
        jdbc.sql("SET LOCAL statement_timeout = '3000ms'").update();
        jdbc.sql("SET LOCAL lock_timeout = '1000ms'").update();
        var ids = jdbc.sql("""
                SELECT id FROM orders WHERE NOT report_processed
                ORDER BY id LIMIT :limit FOR UPDATE SKIP LOCKED
                """).param("limit", batchSize).query(UUID.class).list();
        if (ids.isEmpty()) return 0;
        jdbc.sql("""
                INSERT INTO sales_summary(day, category, order_count, sum_amount_minor)
                SELECT (created_at AT TIME ZONE 'UTC')::date, category, COUNT(*), SUM(amount_minor)
                FROM orders WHERE id IN (:ids)
                GROUP BY (created_at AT TIME ZONE 'UTC')::date, category ORDER BY 1, 2
                ON CONFLICT(day, category) DO UPDATE SET
                  order_count = sales_summary.order_count + EXCLUDED.order_count,
                  sum_amount_minor = sales_summary.sum_amount_minor + EXCLUDED.sum_amount_minor
                """).param("ids", ids).update();
        int marked = jdbc.sql("UPDATE orders SET report_processed = TRUE WHERE id IN (:ids) AND NOT report_processed")
                .param("ids", ids).update();
        if (marked != ids.size()) throw new IllegalStateException("Claimed and marked row counts differ");
        return marked;
    }

    @Transactional(readOnly = true, timeout = 2)
    public long pendingOrders() {
        return jdbc.sql("SELECT COUNT(*) FROM orders WHERE NOT report_processed").query(Long.class).single();
    }


    Report generate(int limit) {
        int effective = Math.min(limit, policy.maxPageSize());
        var rows = IntStream.rangeClosed(1, effective).mapToObj(id -> new Row(id, "synthetic-" + id)).toList();
        return new Report(limit, effective, rows.size(), policy.revision(), rows);
    }
}
