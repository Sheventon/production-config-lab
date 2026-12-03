package com.example.configdemo.config;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Map;
import java.util.Properties;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;
import javax.sql.DataSource;
import com.example.configdemo.flags.FeatureFlagCache;
import com.example.configdemo.flags.FeatureFlagService;
import com.example.configdemo.report.ReportGenerationJob;
import com.example.configdemo.report.ReportService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.cloud.context.scope.refresh.RefreshScope;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

import static org.assertj.core.api.Assertions.*;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {"demo.scheduling.enabled=false", "demo.flags.stale-after=3s"})
@ActiveProfiles("local")
@Testcontainers
class Phase06IntegrationTest {
    private static final String TOKEN = "phase06-test-operator";
    private static final JsonMapper JSON = JsonMapper.builder().build();
    private static final HttpClient HTTP = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(2)).build();
    private static final String FLAG = "/internal/admin/flags/report-generation-enabled";
    @Container
    static final PostgreSQLContainer postgres = new PostgreSQLContainer(DockerImageName.parse(postgresImage()))
            .withCreateContainerCmdModifier(cmd -> cmd.getHostConfig().withPortBindings(
                    new com.github.dockerjava.api.model.PortBinding(
                            com.github.dockerjava.api.model.Ports.Binding.bindIpAndPort("127.0.0.1", 0),
                            new com.github.dockerjava.api.model.ExposedPort(5432))));
    @LocalServerPort int port;
    @Autowired JdbcClient jdbc;
    @Autowired FeatureFlagService flags;
    @Autowired FeatureFlagCache cache;
    @Autowired ReportService reports;
    @Autowired ReportGenerationJob job;
    @Autowired org.springframework.cloud.context.refresh.ContextRefresher refresh;
    @Autowired DataSource dataSource;
    @Autowired org.springframework.context.ApplicationContext context;

    @DynamicPropertySource
    static void properties(DynamicPropertyRegistry r) {
        r.add("spring.datasource.url", postgres::getJdbcUrl);
        r.add("spring.datasource.username", postgres::getUsername);
        r.add("spring.datasource.password", postgres::getPassword);
        r.add("demo.operator-token", () -> TOKEN);
    }

    @BeforeEach
    void baseline() {
        jdbc.sql("DELETE FROM sales_summary").update();
        jdbc.sql("DELETE FROM orders").update();
        jdbc.sql("UPDATE feature_flags SET enabled=true, revision=revision+1, updated_at=clock_timestamp()").update();
    }

    @Test
    @DisplayName("Protected flag REST возвращает committed revision/time, повтор PUT идемпотентен, invalid JSON отклоняется")
    void flagRestContractAndIdempotency() throws Exception {
        assertThat(request("GET", null, false).statusCode()).isEqualTo(401);
        var before = flags.get();
        var first = request("PUT", "{\"enabled\":false}", true);
        assertThat(first.statusCode()).isEqualTo(200);
        var changed = JSON.readTree(first.body());
        assertThat(changed.path("enabled").asBoolean()).isFalse();
        assertThat(changed.path("revision").asLong()).isEqualTo(before.revision()+1);
        assertThat(changed.path("updatedAt").asText()).isEqualTo(flags.get().updatedAt().toString());
        assertThat(JSON.readTree(request("PUT", "{\"enabled\":false}", true).body())).isEqualTo(changed);
        assertThat(JSON.readTree(request("GET", null, true).body())).isEqualTo(changed);
        for (var invalid : new String[]{"{}", "{\"enabled\":null}", "{\"enabled\":\"true\"}", "{\"enabled\":1}", "{\"enabled\":false,\"extra\":1}"}) {
            var result = request("PUT", invalid, true);
            assertThat(result.statusCode()).as(invalid).isEqualTo(400);
            assertThat(JSON.readTree(result.body()).path("code").asText()).isEqualTo("INVALID_REQUEST");
        }
        assertThat(flags.get().revision()).isEqualTo(before.revision()+1);
    }

    @Test
    @DisplayName("Concurrent flag writes сериализуются PostgreSQL, revision монотонна и одно значение соответствует одной revision")
    void concurrentWritesAreAtomic() throws Exception {
        long before = flags.get().revision();
        var gate = new CountDownLatch(1);
        var futures = new ArrayList<CompletableFuture<FeatureFlagService.Flag>>();
        for (int i=0; i<12; i++) {
            boolean enabled = i%2==0;
            futures.add(CompletableFuture.supplyAsync(() -> {
                try { gate.await(); } catch (InterruptedException e) { throw new IllegalStateException(e); }
                return flags.set(enabled);
            }));
        }
        gate.countDown();
        var result = new ArrayList<FeatureFlagService.Flag>();
        for (var future : futures) result.add(future.get(10, TimeUnit.SECONDS));
        var revisions = result.stream().map(FeatureFlagService.Flag::revision).distinct().sorted().toList();
        assertThat(revisions.getLast()).isBetween(before+1, before+12);
        for (long revision : revisions) {
            assertThat(result.stream().filter(v -> v.revision()==revision).map(FeatureFlagService.Flag::enabled).distinct().count()).isEqualTo(1);
        }
        assertThat(flags.get().revision()).isEqualTo(revisions.getLast());
        assertThat(result).contains(flags.get());
    }

    @Test
    @DisplayName("Ошибка в deferred flag commit возвращает 503 и не публикует ложный успешный update")
    void flagCommitFailureIsNotSuccess() throws Exception {
        var before = flags.get();
        jdbc.sql("CREATE FUNCTION reject_flag_commit() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'test commit rejection'; END $$").update();
        jdbc.sql("CREATE CONSTRAINT TRIGGER reject_flag_commit AFTER UPDATE ON feature_flags DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION reject_flag_commit()").update();
        try {
            var response = request("PUT", "{\"enabled\":false}", true);
            assertThat(response.statusCode()).isEqualTo(503);
            assertThat(flags.get()).isEqualTo(before);
        } finally {
            jdbc.sql("DROP TRIGGER reject_flag_commit ON feature_flags").update();
            jdbc.sql("DROP FUNCTION reject_flag_commit()").update();
        }
    }

    @Test
    @DisplayName("Два concurrent transaction claim обрабатывают разные orders без двойного count или потери суммы")
    void concurrentBatchesDoNotDoubleCount() throws Exception {
        seed(1000);
        var gate = new CountDownLatch(1);
        var a = CompletableFuture.supplyAsync(() -> batchAfter(gate));
        var b = CompletableFuture.supplyAsync(() -> batchAfter(gate));
        gate.countDown();
        assertThat(a.get(8, TimeUnit.SECONDS) + b.get(8, TimeUnit.SECONDS)).isEqualTo(400);
        reconcile();
        for (int i=0; i<5 && reports.pendingOrders()>0; i++) reports.generateNextBatch();
        assertThat(reports.pendingOrders()).isZero();
        assertThat(jdbc.sql("SELECT SUM(order_count) FROM sales_summary").query(Long.class).single()).isEqualTo(1000);
        reconcile();
    }

    @Test
    @DisplayName("Ошибка после aggregate до mark откатывает весь batch; повтор обрабатывает исходный backlog один раз")
    void aggregateAndMarkRollbackTogether() {
        seed(200);
        jdbc.sql("CREATE FUNCTION reject_report_mark() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'test mark rejection'; END $$").update();
        jdbc.sql("CREATE TRIGGER reject_report_mark BEFORE UPDATE OF report_processed ON orders FOR EACH ROW EXECUTE FUNCTION reject_report_mark()").update();
        try {
            assertThatThrownBy(reports::generateNextBatch).isInstanceOf(RuntimeException.class);
            assertThat(reports.pendingOrders()).isEqualTo(200);
            assertThat(jdbc.sql("SELECT COUNT(*) FROM sales_summary").query(Long.class).single()).isZero();
        } finally {
            jdbc.sql("DROP TRIGGER reject_report_mark ON orders").update();
            jdbc.sql("DROP FUNCTION reject_report_mark()").update();
        }
        assertThat(reports.generateNextBatch()).isEqualTo(200);
        reconcile();
    }

    @Test
    @DisplayName("SKIP LOCKED обходит чужой order lock, а summary lock ограничен реальным lock_timeout")
    void skipLockedAndBoundedLockTimeout() throws Exception {
        seed(400);
        try (var connection=dataSource.getConnection()) {
            connection.setAutoCommit(false);
            connection.createStatement().execute("SELECT id FROM orders ORDER BY id LIMIT 1 FOR UPDATE");
            assertThat(reports.generateNextBatch()).isEqualTo(200);
            connection.rollback();
        }
        try (var connection=dataSource.getConnection()) {
            connection.setAutoCommit(false);
            connection.createStatement().execute("SELECT * FROM sales_summary FOR UPDATE");
            long start=System.nanoTime();
            assertThatThrownBy(reports::generateNextBatch).isInstanceOf(RuntimeException.class);
            assertThat(Duration.ofNanos(System.nanoTime()-start)).isBetween(Duration.ofMillis(800), Duration.ofSeconds(4));
            connection.rollback();
        }
        reconcile();
    }

    @Test
    @DisplayName("Реальная ошибка DB poll не обновляет timestamp, stale OFF и recovery ON проверяются bounded polling")
    void realSyncFailureAndRecovery() throws Exception {
        cache.poll();
        var successful=cache.state().lastSuccessfulSync();
        assertThat(cache.state().effectiveEnabled()).isTrue();
        jdbc.sql("ALTER TABLE feature_flags RENAME TO unavailable_feature_flags").update();
        try {
            cache.poll();
            assertThat(request("GET", null, true).statusCode()).isEqualTo(503);
            var order = HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/api/orders"))
                    .header("Content-Type", "application/json")
                    .POST(HttpRequest.BodyPublishers.ofString("{\"category\":\"BOOKS\",\"amountMinor\":100,\"quantity\":1}"))
                    .timeout(Duration.ofSeconds(5)).build();
            assertThat(HTTP.send(order, HttpResponse.BodyHandlers.ofString()).statusCode()).isEqualTo(201);
            assertThat(cache.state().lastSuccessfulSync()).isEqualTo(successful);
            await(Duration.ofSeconds(5), () -> !cache.state().effectiveEnabled());
            assertThat(cache.state().reason()).isEqualTo("stale");
        } finally {
            jdbc.sql("ALTER TABLE unavailable_feature_flags RENAME TO feature_flags").update();
        }
        cache.poll();
        assertThat(cache.state().effectiveEnabled()).isTrue();
        assertThat(cache.state().lastSuccessfulSync()).isAfter(successful);
    }

    @Test
    @DisplayName("OFF прекращает новые batches с сохранением backlog и ON возобновляет обработку без Spring refresh")
    void offDrainAndResume() {
        seed(500);
        cache.poll();
        job.execute();
        assertThat(reports.pendingOrders()).isEqualTo(300);
        flags.set(false);
        cache.poll();
        long started=job.state().started();
        for (int i=0; i<4; i++) job.execute();
        assertThat(job.state().started()).isEqualTo(started);
        assertThat(reports.pendingOrders()).isEqualTo(300);
        flags.set(true);
        cache.poll();
        job.execute();
        assertThat(reports.pendingOrders()).isEqualTo(100);
        reconcile();
    }

    @Test
    @DisplayName("RefreshScope не пересоздаёт singleton flag cache, job и общий Hikari datasource")
    void refreshPreservesRuntimeObjects() {
        cache.poll();
        var before=cache.state();
        var pool=dataSource;
        refresh.refresh();
        assertThat(dataSource).isSameAs(pool);
        assertThat(context.getBean(FeatureFlagCache.class)).isSameAs(cache);
        assertThat(context.getBean(ReportGenerationJob.class)).isSameAs(job);
        assertThat(context.getBean(DataSource.class)).isSameAs(pool);
        assertThat(cache.state().lastSuccessfulSync()).isEqualTo(before.lastSuccessfulSync());
        assertThat(cache.state().revision()).isEqualTo(before.revision());
        assertThat(job.state().stopping()).isFalse();
    }

    private int batchAfter(CountDownLatch gate) {
        try { gate.await(); } catch (InterruptedException e) { throw new IllegalStateException(e); }
        return reports.generateNextBatch();
    }
    private void seed(int count) {
        jdbc.sql("INSERT INTO orders SELECT gen_random_uuid(), 'BOOKS', 1, 100, now(), false FROM generate_series(1,:count)").param("count", count).update();
    }
    private void reconcile() {
        assertThat(jdbc.sql("""
            SELECT COUNT(*) FROM
              (SELECT (created_at AT TIME ZONE 'UTC')::date AS day, category, COUNT(*) n, SUM(amount_minor) amount
               FROM orders WHERE report_processed GROUP BY 1,2) o
            FULL JOIN sales_summary s USING(day, category)
            WHERE o.n IS DISTINCT FROM s.order_count OR o.amount IS DISTINCT FROM s.sum_amount_minor
            """).query(Long.class).single()).isZero();
    }
    private HttpResponse<String> request(String method, String body, boolean auth) throws Exception {
        var builder=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+FLAG)).timeout(Duration.ofSeconds(6));
        if (auth) builder.header("Authorization", "Bearer "+TOKEN);
        if (body!=null) builder.header("Content-Type", "application/json");
        return HTTP.send(builder.method(method, body==null ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofString(body)).build(), HttpResponse.BodyHandlers.ofString());
    }
    private void await(Duration timeout, BooleanSupplier condition) throws Exception {
        long end=System.nanoTime()+timeout.toNanos();
        while (!condition.getAsBoolean() && System.nanoTime()<end) Thread.sleep(20);
        assertThat(condition.getAsBoolean()).isTrue();
    }
    private static String postgresImage() {
        try {
            var p=new Properties();
            try (var input=Files.newInputStream(Path.of(System.getProperty("lab.root"), "versions.env"))) { p.load(input); }
            return p.getProperty("POSTGRES_IMAGE");
        } catch (Exception e) { throw new IllegalStateException(e); }
    }
}
