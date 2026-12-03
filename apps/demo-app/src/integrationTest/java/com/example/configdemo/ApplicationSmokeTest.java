package com.example.configdemo;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Properties;

import com.github.dockerjava.api.model.ExposedPort;
import com.github.dockerjava.api.model.PortBinding;
import com.github.dockerjava.api.model.Ports;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.context.ApplicationContext;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import tools.jackson.databind.json.JsonMapper;

import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ActiveProfiles("local")
@Testcontainers
class ApplicationSmokeTest {

    @Container
    static final PostgreSQLContainer postgres = new PostgreSQLContainer(postgresImage())
            .withCreateContainerCmdModifier(command -> command.getHostConfig().withPortBindings(
                    new PortBinding(Ports.Binding.bindIpAndPort("127.0.0.1", 0), ExposedPort.tcp(5432))));

    @LocalServerPort
    int port;

    @Autowired
    ApplicationContext context;

    @DynamicPropertySource
    static void database(DynamicPropertyRegistry properties) {
        properties.add("demo.operator-token", () -> "test-smoke-operator-token");
        properties.add("spring.datasource.url", postgres::getJdbcUrl);
        properties.add("spring.datasource.username", postgres::getUsername);
        properties.add("spring.datasource.password", postgres::getPassword);
    }

    @Test
    @DisplayName("Local приложение запускает MVC и отдаёт health, probes, info и реальные JVM metrics с активным verifier")
    void exposesOperationalEndpoints() throws Exception {
        assertThat(context.containsBean("compositeCompatibilityVerifier")).isTrue();
        var client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(3)).build();
        var json = JsonMapper.builder().build();
        for (String endpoint : new String[]{"health", "health/liveness", "health/readiness", "info", "prometheus"}) {
            var request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/actuator/" + endpoint))
                    .timeout(Duration.ofSeconds(5)).GET().build();
            var response = client.send(request, HttpResponse.BodyHandlers.ofString());
            assertThat(response.statusCode()).as(endpoint).isEqualTo(200);
            if (endpoint.startsWith("health")) {
                assertThat(json.readTree(response.body()).path("status").asText()).isEqualTo("UP");
            }
            if (endpoint.equals("prometheus")) {
                assertThat(response.body()).contains("jvm_memory_used_bytes", "process_uptime_seconds");
            }
        }
    }

    private static String postgresImage() {
        var versions = new Properties();
        var file = Path.of(System.getProperty("lab.root"), "versions.env");
        try (var input = Files.newInputStream(file)) {
            versions.load(input);
            return versions.getProperty("POSTGRES_IMAGE");
        } catch (java.io.IOException failure) {
            throw new java.io.UncheckedIOException(failure);
        }
    }
}
