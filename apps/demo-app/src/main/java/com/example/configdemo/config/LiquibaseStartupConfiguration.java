package com.example.configdemo.config;

import java.sql.SQLException;

import javax.sql.DataSource;

import liquibase.exception.LiquibaseException;
import liquibase.integration.spring.SpringLiquibase;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration(proxyBeanMethods = false)
class LiquibaseStartupConfiguration {

    static final long STARTUP_LOCK_KEY = 0x434C4142L;

    @Bean
    @ConditionalOnProperty(prefix = "spring.liquibase", name = "enabled", matchIfMissing = true)
    SpringLiquibase liquibase(DataSource dataSource, @Value("${spring.liquibase.change-log}") String changeLog) {
        var liquibase = new SerializedLiquibase();
        liquibase.setDataSource(dataSource);
        liquibase.setChangeLog(changeLog);
        return liquibase;
    }

    private static final class SerializedLiquibase extends SpringLiquibase {

        @Override
        public void afterPropertiesSet() throws LiquibaseException {
            // Liquibase may create its own tracking tables before its migration lock is usable.
            // A separate transaction keeps the advisory lock across Liquibase's internal commits.
            try (var connection = getDataSource().getConnection()) {
                connection.setAutoCommit(false);
                try {
                    try (var settings = connection.createStatement()) {
                        settings.execute("SET LOCAL lock_timeout = '60s'");
                    }
                    try (var lock = connection.prepareStatement("SELECT pg_advisory_xact_lock(?)")) {
                        lock.setLong(1, STARTUP_LOCK_KEY);
                        lock.execute();
                    }
                    super.afterPropertiesSet();
                } finally {
                    connection.rollback();
                }
            } catch (SQLException failure) {
                throw new LiquibaseException("PostgreSQL schema startup lock failed", failure);
            }
        }
    }
}
