package com.example.configdemo.config;

import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.DriverManager;
import java.util.Properties;

import com.github.dockerjava.api.model.ExposedPort;
import com.github.dockerjava.api.model.PortBinding;
import com.github.dockerjava.api.model.Ports;
import liquibase.Contexts;
import liquibase.LabelExpression;
import liquibase.Liquibase;
import liquibase.database.jvm.JdbcConnection;
import liquibase.resource.ClassLoaderResourceAccessor;
import liquibase.resource.DirectoryResourceAccessor;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

import static org.assertj.core.api.Assertions.assertThat;

@Testcontainers
class SchemaUpgradeTest {

    private static final String MASTER = "db/changelog/db.changelog-master.yaml";

    @Container
    static final PostgreSQLContainer postgres = new PostgreSQLContainer(postgresImage())
            .withCreateContainerCmdModifier(command -> command.getHostConfig().withPortBindings(
                    new PortBinding(Ports.Binding.bindIpAndPort("127.0.0.1", 0), ExposedPort.tcp(5432))));

    @TempDir
    Path legacy;

    @Test
    @DisplayName("Обновление прежнего changelog сохраняет checksum и данные, добавляет v3 schema, повтор не дублирует seed")
    void upgradesWithoutRewritingHistory() throws Exception {
        Path changelog = legacy.resolve(MASTER);
        Files.createDirectories(changelog.getParent());
        Files.writeString(changelog, """
                databaseChangeLog:
                  - changeSet:
                      id: 001-payments
                      author: config-lab
                      changes:
                        - sqlFile:
                            path: 001-payments.sql
                            relativeToChangelogFile: true
                """);
        try (var input = getClass().getResourceAsStream("/db/changelog/001-payments.sql")) {
            Files.copy(input, changelog.resolveSibling("001-payments.sql"));
        }
        try (var resources = new DirectoryResourceAccessor(legacy);
             var connection = DriverManager.getConnection(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword());
             var liquibase = new Liquibase(MASTER, resources, new JdbcConnection(connection))) {
            liquibase.update(new Contexts(), new LabelExpression());
        }
        String checksum;
        try (var connection = DriverManager.getConnection(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword());
             var statement = connection.createStatement()) {
            statement.execute("""
                    INSERT INTO payments VALUES ('00000000-0000-0000-0000-000000000001',
                    'legacy-key', 'legacy-user', 123, 'USD', 'PRIMARY', 'UNKNOWN', now(), now())
                    """);
            try (var row = statement.executeQuery("SELECT md5sum FROM databasechangelog WHERE id = '001-payments'")) {
                assertThat(row.next()).isTrue();
                checksum = row.getString(1);
            }
        }
        for (int run = 0; run < 2; run++) {
            try (var resources = new ClassLoaderResourceAccessor();
                 var connection = DriverManager.getConnection(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword());
                 var liquibase = new Liquibase(MASTER, resources, new JdbcConnection(connection))) {
                liquibase.update(new Contexts(), new LabelExpression());
            }
        }
        try (var connection = DriverManager.getConnection(postgres.getJdbcUrl(), postgres.getUsername(), postgres.getPassword());
             var statement = connection.createStatement()) {
            try (var row = statement.executeQuery("SELECT amount_minor FROM payments")) {
                assertThat(row.next()).isTrue();
                assertThat(row.getLong(1)).isEqualTo(123);
                assertThat(row.next()).isFalse();
            }
            try (var row = statement.executeQuery("SELECT md5sum FROM databasechangelog WHERE id = '001-payments'")) {
                assertThat(row.next()).isTrue();
                assertThat(row.getString(1)).isEqualTo(checksum);
            }
            try (var row = statement.executeQuery("SELECT count(*) FROM feature_flags")) {
                assertThat(row.next()).isTrue();
                assertThat(row.getInt(1)).isEqualTo(1);
            }
        }
    }

    private static DockerImageName postgresImage() {
        var versions = new Properties();
        var root = Path.of(System.getProperty("lab.root"));
        try (var input = Files.newInputStream(root.resolve("versions.env"))) {
            versions.load(input);
            return DockerImageName.parse(versions.getProperty("POSTGRES_IMAGE"));
        } catch (java.io.IOException failure) {
            throw new java.io.UncheckedIOException(failure);
        }
    }
}
