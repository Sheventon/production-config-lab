package com.example.configdemo.config;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Map;
import java.util.Properties;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;

import javax.sql.DataSource;

import com.github.dockerjava.api.model.ExposedPort;
import com.github.dockerjava.api.model.PortBinding;
import com.github.dockerjava.api.model.Ports;
import io.micrometer.core.instrument.MeterRegistry;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.ApplicationContext;
import org.springframework.cloud.context.scope.refresh.RefreshScope;
import org.springframework.test.util.AopTestUtils;
import feign.Client;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.GenericContainer;
import org.testcontainers.containers.wait.strategy.Wait;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;
import org.testcontainers.utility.MountableFile;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = "demo.scheduling.enabled=false")
@ActiveProfiles("local")
@Testcontainers
class Phase02IntegrationTest {

    private static final Path ROOT = Path.of(System.getProperty("lab.root"));
    private static final Path EVIDENCE = ROOT.resolve("artifacts/v3-phase02");
    private static final HttpClient HTTP = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(3)).build();
    private static final JsonMapper JSON = JsonMapper.builder().build();
    private static final String TOKEN = UUID.randomUUID().toString();
    private static final String ORDER = """
            {"category":"BOOKS","amountMinor":1200,"quantity":2}
            """;

    @Container
    static final PostgreSQLContainer postgres = new PostgreSQLContainer(image("POSTGRES_IMAGE"))
            .withCreateContainerCmdModifier(cmd -> cmd.getHostConfig().withPortBindings(loopback(5432)));

    @Container
    static final GenericContainer<?> wireMock = new GenericContainer<>(image("WIREMOCK_IMAGE"))
            .withExposedPorts(8080)
            .withCreateContainerCmdModifier(cmd -> cmd.getHostConfig().withPortBindings(loopback(8080)))
            .withCopyFileToContainer(MountableFile.forHostPath(ROOT.resolve("infra/wiremock/mappings")),
                    "/home/wiremock/mappings")
            .withCommand("--async-response-enabled=true", "--max-request-journal-entries=512")
            .waitingFor(Wait.forHttp("/__admin/mappings"));

    @LocalServerPort
    int port;

    @Autowired
    JdbcClient jdbc;

    @Autowired
    DataSource dataSource;

    @Autowired
    EffectiveStatusPolicy policy;

    @Autowired
    MeterRegistry metrics;

    @DynamicPropertySource
    static void properties(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", postgres::getJdbcUrl);
        registry.add("spring.datasource.username", postgres::getUsername);
        registry.add("spring.datasource.password", postgres::getPassword);
        registry.add("demo.mock.base-url", Phase02IntegrationTest::mockUrl);
        registry.add("demo.operator-token", () -> TOKEN);
        registry.add("demo.pod.uid", () -> "phase02-pod");
        registry.add("demo.pod.name", () -> "phase02-demo");
    }

    @BeforeEach
    void baseline() throws Exception {
        policy.publish(new StatusPolicy(1, Duration.ofMillis(500), Duration.ofSeconds(4),
                2, Duration.ofMillis(100)));
        assertThat(admin("POST", "/__admin/mappings/reset", null).statusCode()).isEqualTo(200);
        assertThat(admin("DELETE", "/__admin/requests", null).statusCode()).isEqualTo(200);
    }

    @Test
    @DisplayName("POST подтверждает committed заказ, JPA GET возвращает его поля, SQL и метрика подтверждают запись")
    void createsCommittedOrder() throws Exception {
        long before = countOrders();
        double committed = metrics.counter("demo.orders.committed").count();
        var response = request("POST", "/api/orders", ORDER);
        assertThat(response.statusCode()).isEqualTo(201);
        var body = JSON.readTree(response.body());
        assertThat(body.path("status").asText()).isEqualTo("CREATED");
        assertThat(body.path("podUid").asText()).isEqualTo("phase02-pod");
        String id = body.path("orderId").asText();
        assertThat(response.headers().firstValue("Location")).contains("/api/orders/" + id);
        // A separate connection sees only committed rows under READ COMMITTED.
        try (var connection = dataSource.getConnection();
             var statement = connection.prepareStatement("SELECT amount_minor, quantity, report_processed FROM orders WHERE id = ?")) {
            statement.setObject(1, UUID.fromString(id));
            try (var row = statement.executeQuery()) {
                assertThat(row.next()).isTrue();
                assertThat(row.getLong(1)).isEqualTo(1200);
                assertThat(row.getInt(2)).isEqualTo(2);
                assertThat(row.getBoolean(3)).isFalse();
            }
        }
        var found = request("GET", "/api/orders/" + id, null);
        assertThat(found.statusCode()).isEqualTo(200);
        var order = JSON.readTree(found.body());
        assertThat(order.path("category").asText()).isEqualTo("BOOKS");
        assertThat(order.path("amountMinor").asLong()).isEqualTo(1200);
        assertThat(order.path("quantity").asInt()).isEqualTo(2);
        assertThat(order.path("createdAt").asText()).isNotBlank();
        assertThat(countOrders()).isEqualTo(before + 1);
        assertThat(metrics.counter("demo.orders.committed").count()).isEqualTo(committed + 1);
        assertThat(metrics.find("demo.order.duration").tag("outcome", "CREATED").timer().count()).isPositive();
        save("order-created.json", response.body());
        save("order-read.json", found.body());
    }

    @Test
    @DisplayName("Ошибка при commit возвращает 503, откатывает заказ и не увеличивает committed counter")
    void failedCommitDoesNotReportCreated() throws Exception {
        jdbc.sql("""
                CREATE FUNCTION reject_order_commit() RETURNS trigger LANGUAGE plpgsql AS
                $$ BEGIN RAISE EXCEPTION 'test commit rejection'; END; $$;
                CREATE CONSTRAINT TRIGGER reject_commit AFTER INSERT ON orders
                DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION reject_order_commit();
                """).update();
        long before = countOrders();
        double committed = metrics.counter("demo.orders.committed").count();
        try {
            var response = request("POST", "/api/orders", ORDER);
            assertError(response, 503, "DEPENDENCY_UNAVAILABLE");
            assertThat(response.body()).doesNotContain("test commit rejection", "Exception");
            assertThat(countOrders()).isEqualTo(before);
            assertThat(metrics.counter("demo.orders.committed").count()).isEqualTo(committed);
            save("order-commit-rejected.json", response.body());
        } finally {
            jdbc.sql("DROP TRIGGER reject_commit ON orders; DROP FUNCTION reject_order_commit()").update();
        }
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "{}", "{", "null", "{\"category\":0,\"amountMinor\":1,\"quantity\":1}",
            "{\"category\":\"FOOD\",\"amountMinor\":1,\"quantity\":1}",
            "{\"category\":\"BOOKS\",\"amountMinor\":0,\"quantity\":1}",
            "{\"category\":\"BOOKS\",\"amountMinor\":100000001,\"quantity\":1}",
            "{\"category\":\"BOOKS\",\"amountMinor\":1,\"quantity\":0}",
            "{\"category\":\"BOOKS\",\"amountMinor\":1,\"quantity\":101}",
            "{\"category\":\"BOOKS\",\"amountMinor\":1.5,\"quantity\":1}",
            "{\"category\":\"BOOKS\",\"amountMinor\":\"1\",\"quantity\":1}",
            "{\"category\":\"BOOKS\",\"amountMinor\":1,\"quantity\":1,\"extra\":true}"
    })
    @DisplayName("Невалидный JSON или поля заказа возвращают ограниченную ошибку 400 без записи")
    void rejectsInvalidOrder(String body) throws Exception {
        long before = countOrders();
        assertError(request("POST", "/api/orders", body), 400, "INVALID_REQUEST");
        assertThat(countOrders()).isEqualTo(before);
    }

    @Test
    @DisplayName("Слишком длинная строка JSON отклоняется без сохранения заказа и без раскрытия содержимого")
    void boundsJsonInput() throws Exception {
        String marker = "synthetic-sensitive-marker";
        String body = "{\"category\":\"" + marker + "x".repeat(5000) + "\",\"amountMinor\":1,\"quantity\":1}";
        var response = request("POST", "/api/orders", body);
        assertError(response, 400, "INVALID_REQUEST");
        assertThat(response.body()).doesNotContain(marker, "Exception");
    }

    @Test
    @DisplayName("Границы amountMinor и quantity принимаются, неизвестный UUID даёт 404, неверный UUID даёт 400")
    void acceptsOrderBoundsAndHandlesMissing() throws Exception {
        assertThat(request("POST", "/api/orders",
                "{\"category\":\"HOME\",\"amountMinor\":100000000,\"quantity\":100}").statusCode()).isEqualTo(201);
        assertThat(request("POST", "/api/orders",
                "{\"category\":\"ELECTRONICS\",\"amountMinor\":1,\"quantity\":1}").statusCode()).isEqualTo(201);
        assertError(request("GET", "/api/orders/" + UUID.randomUUID(), null), 404, "NOT_FOUND");
        assertError(request("GET", "/api/orders/invalid", null), 400, "INVALID_REQUEST");
    }

    @Test
    @DisplayName("Liquibase создаёт три таблицы, pending индекс и один baseline flag без платёжных таблиц и фоновой обработки")
    void migratesBaselineSchema() throws Exception {
        assertThat(jdbc.sql("SELECT count(*) FROM feature_flags").query(Long.class).single()).isEqualTo(1);
        var flag = jdbc.sql("SELECT enabled, revision, updated_at FROM feature_flags WHERE name = 'report-generation-enabled'")
                .query().singleRow();
        assertThat(flag.get("enabled")).isEqualTo(true);
        assertThat(flag.get("revision")).isEqualTo(1L);
        assertThat(flag.get("updated_at")).isNotNull();
        assertThat(jdbc.sql("SELECT count(*) FROM sales_summary").query(Long.class).single()).isZero();
        String index = jdbc.sql("SELECT indexdef FROM pg_indexes WHERE indexname = 'orders_pending_idx'")
                .query(String.class).single();
        assertThat(index).contains("WHERE (NOT report_processed)");
        assertThat(jdbc.sql("SELECT count(*) FROM information_schema.tables WHERE table_name = 'payments'")
                .query(Long.class).single()).isZero();
        save("schema-baseline.json", JSON.writeValueAsString(Map.of("flag", flag, "pendingIndex", index)));
    }

    @Test
    @DisplayName("Bounded workload принимает 0 и 500 мс, отчёт возвращает baseline 500 синтетических строк")
    void boundsWorkAndReports() throws Exception {
        for (int duration : new int[]{0, 500}) {
            var response = request("GET", "/api/demo/work?durationMs=" + duration, null);
            assertThat(response.statusCode()).isEqualTo(200);
            var body = JSON.readTree(response.body());
            assertThat(body.path("podUid").asText()).isEqualTo("phase02-pod");
            assertThat(body.path("maxHeapBytes").asLong()).isPositive();
            assertThat(body.path("checksum").asLong()).isPositive();
            assertThat(body.path("elapsedMs").asLong()).isBetween((long) duration, duration + 3000L);
        }
        var response = request("GET", "/api/demo/reports?limit=1000", null);
        assertThat(response.statusCode()).isEqualTo(200);
        var report = JSON.readTree(response.body());
        assertThat(report.path("requestedLimit").asInt()).isEqualTo(1000);
        assertThat(report.path("effectiveLimit").asInt()).isEqualTo(500);
        assertThat(report.path("returnedCount").asInt()).isEqualTo(500);
        assertThat(report.path("rows").size()).isEqualTo(500);
        var small = request("GET", "/api/demo/reports?limit=1", null);
        assertThat(JSON.readTree(small.body()).path("rows").size()).isEqualTo(1);
        save("report-baseline.json", response.body());
    }

    @ParameterizedTest
    @ValueSource(strings = {"/api/demo/work?durationMs=-1", "/api/demo/work?durationMs=501",
            "/api/demo/work?durationMs=wrong", "/api/demo/reports?limit=0", "/api/demo/reports?limit=1001",
            "/api/demo/payment-status/bad%21", "/api/demo/payment-status/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"})
    @DisplayName("Параметры workload, report и external ID ограничены до выполнения работы")
    void rejectsInvalidQuery(String path) throws Exception {
        assertError(request("GET", path, null), 400, "INVALID_REQUEST");
        assertThat(journal().path("requests").size()).isZero();
    }

    @Test
    @DisplayName("Read-only status делает один реальный GET и возвращает KNOWN с baseline revision")
    void readsKnownStatus() throws Exception {
        var response = request("GET", "/api/demo/payment-status/known-probe", null);
        assertThat(response.statusCode()).isEqualTo(200);
        var result = JSON.readTree(response.body());
        assertThat(result.path("status").asText()).isEqualTo("KNOWN");
        assertThat(result.path("attempts").asInt()).isEqualTo(1);
        assertThat(result.path("effectiveRevision").asLong()).isEqualTo(1);
        assertOnlyGetAttempts(1);
        save("status-known.json", response.body());
    }

    @Test
    @DisplayName("Реальный fault 6000 мс при read timeout 4 с делает два GET, возвращает 202 UNKNOWN и не пишет в БД")
    void actualBaselineTimeout() throws Exception {
        assertThat(admin("POST", "/__admin/mappings",
                Files.readString(ROOT.resolve("infra/wiremock/faults/status-delay.json"))).statusCode()).isEqualTo(201);
        long before = countOrders();
        double attempts = metrics.counter("demo.status.attempts", "outcome", "TIMEOUT").count();
        long start = System.nanoTime();
        var response = request("GET", "/api/demo/payment-status/timeout-probe", null);
        long elapsedMs = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - start);
        assertThat(response.statusCode()).isEqualTo(202);
        var result = JSON.readTree(response.body());
        assertThat(result.path("status").asText()).isEqualTo("UNKNOWN");
        assertThat(result.path("attempts").asInt()).isEqualTo(2);
        assertThat(result.path("effectiveRevision").asLong()).isEqualTo(1);
        assertThat(elapsedMs).isBetween(7900L, 11500L);
        assertThat(result.path("elapsedMs").asLong()).isBetween(7900L, 11500L);
        assertOnlyGetAttempts(2);
        assertThat(countOrders()).isEqualTo(before);
        assertThat(metrics.counter("demo.status.attempts", "outcome", "TIMEOUT").count()).isEqualTo(attempts + 2);
        save("status-timeout.json", JSON.writeValueAsString(Map.of("response", result, "elapsedMs", elapsedMs)));
        save("status-timeout-journal.json", JSON.writeValueAsString(journal()));
        var liveness = request("GET", "/actuator/health/liveness", null);
        assertThat(liveness.statusCode()).isEqualTo(200);
        assertThat(JSON.readTree(liveness.body()).path("status").asText()).isEqualTo("UP");
    }

    @Test
    @DisplayName("In-flight GET сохраняет один immutable snapshot для всех попыток, новый запрос использует новый snapshot")
    void capturesPolicyOnce() throws Exception {
        policy.publish(new StatusPolicy(2, Duration.ofMillis(100), Duration.ofMillis(350),
                2, Duration.ofMillis(10)));
        stub(200, "{\"status\":\"KNOWN\"}", 1500);
        var inFlight = CompletableFuture.supplyAsync(() -> {
            try {
                return request("GET", "/api/demo/payment-status/snapshot-probe", null);
            } catch (Exception failure) {
                throw new RuntimeException(failure);
            }
        });
        await(() -> metrics.get("demo.status.inflight").gauge().value() == 1);
        policy.publish(new StatusPolicy(3, Duration.ofMillis(100), Duration.ofMillis(100),
                1, Duration.ZERO));
        var firstResponse = inFlight.get(5, TimeUnit.SECONDS);
        assertThat(firstResponse.statusCode()).isEqualTo(202);
        var first = JSON.readTree(firstResponse.body());
        assertThat(first.path("elapsedMs").asLong()).isBetween(650L, 3000L);
        assertThat(first.path("effectiveRevision").asLong()).isEqualTo(2);
        assertThat(first.path("attempts").asInt()).isEqualTo(2);
        var second = JSON.readTree(request("GET", "/api/demo/payment-status/new-probe", null).body());
        assertThat(second.path("effectiveRevision").asLong()).isEqualTo(3);
        assertThat(second.path("attempts").asInt()).isEqualTo(1);
        assertOnlyGetAttempts(3);
    }

    @ParameterizedTest
    @ValueSource(ints = {400, 404, 429, 503})
    @DisplayName("Status повторяет допустимый transient 503 и прекращает попытки на прочих 4xx")
    void boundsRetriesByHttpResult(int status) throws Exception {
        stub(status, "{}", 0);
        var response = request("GET", "/api/demo/payment-status/error-probe", null);
        assertThat(response.statusCode()).isEqualTo(202);
        int expected = status == 503 ? 2 : 1;
        assertThat(JSON.readTree(response.body()).path("attempts").asInt()).isEqualTo(expected);
        assertOnlyGetAttempts(expected);
    }

    @Test
    @DisplayName("Повреждённый JSON upstream даёт UNKNOWN без повторов и без вывода payload")
    void handlesMalformedUpstream() throws Exception {
        stub(200, "not-json", 0);
        var response = request("GET", "/api/demo/payment-status/malformed", null);
        assertThat(response.statusCode()).isEqualTo(202);
        assertThat(response.body()).doesNotContain("not-json", "Exception");
        assertOnlyGetAttempts(1);
    }

    @Test
    @DisplayName("Диагностика защищена token, показывает actual identity и baseline, probes и scrape доступны")
    void exposesActualDiagnosticsAndMetrics() throws Exception {
        assertError(request("GET", "/internal/demo/state", null), 401, "UNAUTHORIZED");
        var bad = send("GET", app("/internal/demo/state"), null, "invalid-token");
        assertError(bad, 401, "UNAUTHORIZED");
        var response = send("GET", app("/internal/demo/state"), null, TOKEN);
        assertThat(response.statusCode()).isEqualTo(200);
        var state = JSON.readTree(response.body());
        assertThat(state.path("podUid").asText()).isEqualTo("phase02-pod");
        assertThat(state.path("podName").asText()).isEqualTo("phase02-demo");
        assertThat(state.path("maxHeapBytes").asLong()).isEqualTo(Runtime.getRuntime().maxMemory());
        assertThat(state.path("jvmStartedAt").asText()).isNotBlank();
        assertThat(state.path("configMode").asText()).isEqualTo("local");
        assertThat(state.path("refreshGeneration").asLong()).isZero();
        assertThat(state.path("flagState").asText()).isEqualTo("uninitialized");
        assertThat(state.path("flagLastSuccessfulSync").isNull()).isTrue();
        assertThat(state.path("statusPolicy").path("readTimeout").asText()).isEqualTo("PT4S");
        for (String path : new String[]{"health", "health/liveness", "health/readiness"}) {
            var health = request("GET", "/actuator/" + path, null);
            assertThat(health.statusCode()).isEqualTo(200);
            assertThat(JSON.readTree(health.body()).path("status").asText()).isEqualTo("UP");
        }
        request("POST", "/api/orders", ORDER);
        request("GET", "/api/demo/payment-status/metric-probe", null);
        var scrape = request("GET", "/actuator/prometheus", null);
        assertThat(scrape.statusCode()).isEqualTo(200);
        assertThat(scrape.body()).contains("demo_orders_committed_total", "demo_order_duration_seconds_count",
                "demo_jvm_max_heap_bytes", "demo_status_read_timeout_seconds 4.0", "demo_status_max_attempts 2.0",
                "demo_report_max_page_size 500.0", "jvm_memory_used_bytes", "http_server_requests_seconds_count");
        assertThat(scrape.body()).contains("demo_flag_effective_enabled 0.0", "demo_report_rows_processed_total 0.0");
        assertThat(scrape.body()).doesNotContain("demo_config_apply_total", TOKEN);
        save("diagnostics.json", response.body());
        save("prometheus.txt", scrape.body());
    }

    @Test
    @DisplayName("Endpoints создания платежей и routing отсутствуют")
    void excludesFutureAndRemovedApis() throws Exception {
        assertError(request("POST", "/api/payments", "{}"), 404, "NOT_FOUND");
        assertError(request("GET", "/internal/admin/flags/report-generation-enabled", null), 401, "UNAUTHORIZED");
    }

    @Autowired
    ApplicationContext applicationContext;

    @Test
    @DisplayName("RefreshScope пересоздаёт candidate до применения, Hikari и Feign transport сохраняют identity")
    void keepsStatefulSingletonsOnRefresh() throws Exception {
        var candidate = applicationContext.getBean(StatusPolicyCandidate.class);
        var target = AopTestUtils.getTargetObject(candidate);
        var transport = applicationContext.getBean(Client.class);
        var data = applicationContext.getBean(DataSource.class);
        var oldPolicy = applicationContext.getBean(EffectiveStatusPolicy.class);
        applicationContext.getBean(RefreshScope.class).refreshAll();
        assertThat(applicationContext.getBean(StatusPolicyCandidate.class)).isSameAs(candidate);
        assertThat((Object) AopTestUtils.getTargetObject(candidate)).isNotSameAs(target);
        assertThat(applicationContext.getBean(Client.class)).isSameAs(transport);
        assertThat(applicationContext.getBean(DataSource.class)).isSameAs(data);
        assertThat(applicationContext.getBean(EffectiveStatusPolicy.class)).isSameAs(oldPolicy);
        assertThat(policy.snapshot().readTimeout()).isEqualTo(Duration.ofSeconds(4));
    }

    @Test
    @DisplayName("Настоящий Bus Jackson converter принимает timestamp события при строгом REST mapper")
    void readsRealBusEventWithStrictRestMapper() throws Exception {
        var mapper = applicationContext.getBean(tools.jackson.databind.ObjectMapper.class);
        var type = Class.forName("org.springframework.cloud.bus.jackson.BusJacksonMessageConverter");
        var constructor = type.getDeclaredConstructor(tools.jackson.databind.ObjectMapper.class);
        constructor.setAccessible(true);
        var converter = (org.springframework.messaging.converter.AbstractMessageConverter) constructor.newInstance(mapper);
        ((org.springframework.beans.factory.InitializingBean) converter).afterPropertiesSet();
        var bytes = """
                {"type":"RefreshRemoteApplicationEvent","timestamp":123,"originService":"config-server:8888:test",
                 "destinationService":"production-config-demo:**","id":"test-event"}
                """.getBytes(java.nio.charset.StandardCharsets.UTF_8);
        var message = org.springframework.messaging.support.MessageBuilder.withPayload(bytes)
                .setHeader(org.springframework.messaging.MessageHeaders.CONTENT_TYPE, "application/json").build();
        var result = converter.fromMessage(message, org.springframework.cloud.bus.event.RemoteApplicationEvent.class);
        assertThat(result).isInstanceOf(org.springframework.cloud.bus.event.RefreshRemoteApplicationEvent.class);
        assertThat(((org.springframework.cloud.bus.event.RemoteApplicationEvent) result).getId()).isEqualTo("test-event");
    }

    private HttpResponse<String> request(String method, String path, String body) throws Exception {
        return send(method, app(path), body, null);
    }

    private String app(String path) {
        return "http://127.0.0.1:" + port + path;
    }

    private static HttpResponse<String> admin(String method, String path, String body) throws Exception {
        return send(method, mockUrl() + path, body, null);
    }

    private static HttpResponse<String> send(String method, String url, String body, String token) throws Exception {
        var request = HttpRequest.newBuilder(URI.create(url)).timeout(Duration.ofSeconds(20))
                .method(method, body == null ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofString(body));
        if (body != null) request.header("Content-Type", "application/json");
        if (token != null) request.header("Authorization", "Bearer " + token);
        return HTTP.send(request.build(), HttpResponse.BodyHandlers.ofString());
    }

    private static String mockUrl() {
        return "http://127.0.0.1:" + wireMock.getMappedPort(8080);
    }

    private void stub(int status, String body, int delay) throws Exception {
        var mapping = Map.of("priority", 1, "request", Map.of("method", "GET", "urlPathPattern", "/provider/status/.*"),
                "response", Map.of("status", status, "body", body, "fixedDelayMilliseconds", delay));
        assertThat(admin("POST", "/__admin/mappings", JSON.writeValueAsString(mapping)).statusCode()).isEqualTo(201);
    }

    private JsonNode journal() throws Exception {
        return JSON.readTree(admin("GET", "/__admin/requests", null).body());
    }

    private void assertOnlyGetAttempts(int expected) throws Exception {
        var requests = journal().path("requests");
        assertThat(requests.size()).isEqualTo(expected);
        for (var request : requests) {
            assertThat(request.path("request").path("method").asText()).isEqualTo("GET");
            assertThat(request.path("request").path("url").asText()).startsWith("/provider/status/");
        }
    }

    private long countOrders() {
        return jdbc.sql("SELECT count(*) FROM orders").query(Long.class).single();
    }

    private static void assertError(HttpResponse<String> response, int status, String code) throws Exception {
        assertThat(response.statusCode()).isEqualTo(status);
        var body = JSON.readTree(response.body());
        assertThat(body.path("code").asText()).isEqualTo(code);
        assertThat(body.path("message").asText()).isNotBlank();
        assertThat(body.size()).isEqualTo(2);
    }

    private static void save(String file, String body) throws IOException {
        Files.createDirectories(EVIDENCE);
        Files.writeString(EVIDENCE.resolve(file), body);
    }

    private static void await(BooleanSupplier condition) throws Exception {
        long deadline = System.nanoTime() + Duration.ofSeconds(3).toNanos();
        while (!condition.getAsBoolean() && System.nanoTime() < deadline) {
            Thread.sleep(10);
        }
        assertThat(condition.getAsBoolean()).isTrue();
    }

    private static PortBinding loopback(int port) {
        return new PortBinding(Ports.Binding.bindIpAndPort("127.0.0.1", 0), ExposedPort.tcp(port));
    }

    private static DockerImageName image(String name) {
        var properties = new Properties();
        try (var input = Files.newInputStream(ROOT.resolve("versions.env"))) {
            properties.load(input);
            return DockerImageName.parse(properties.getProperty(name));
        } catch (IOException failure) {
            throw new java.io.UncheckedIOException(failure);
        }
    }
}
