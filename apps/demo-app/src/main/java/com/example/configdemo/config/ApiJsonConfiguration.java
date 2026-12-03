package com.example.configdemo.config;

import org.springframework.boot.jackson.autoconfigure.JsonFactoryBuilderCustomizer;
import org.springframework.boot.jackson.autoconfigure.JsonMapperBuilderCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import tools.jackson.core.StreamReadConstraints;
import tools.jackson.databind.DeserializationFeature;
import tools.jackson.databind.MapperFeature;
import tools.jackson.databind.cfg.EnumFeature;
import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import org.springframework.cloud.bus.event.RefreshRemoteApplicationEvent;
import org.springframework.cloud.bus.event.AckRemoteApplicationEvent;

@Configuration(proxyBeanMethods = false)
class ApiJsonConfiguration {

    @Bean
    JsonFactoryBuilderCustomizer boundJsonInput() {
        return builder -> builder.streamReadConstraints(StreamReadConstraints.builder()
                .maxDocumentLength(16_384)
                .maxStringLength(4_096)
                .maxNestingDepth(32)
                .build());
    }

    @Bean
    JsonMapperBuilderCustomizer strictJsonValues() {
        return builder -> builder
                .addMixIn(RefreshRemoteApplicationEvent.class, BusTimestamp.class)
                .addMixIn(AckRemoteApplicationEvent.class, BusTimestamp.class)
                .disable(MapperFeature.ALLOW_COERCION_OF_SCALARS)
                .disable(DeserializationFeature.ACCEPT_FLOAT_AS_INT)
                .enable(DeserializationFeature.FAIL_ON_TRAILING_TOKENS)
                .enable(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES)
                .enable(EnumFeature.FAIL_ON_NUMBERS_FOR_ENUMS);
    }
    // Bus serializes ApplicationEvent.timestamp, which has no deserialization setter.
    @JsonIgnoreProperties(value = "timestamp", allowGetters = true)
    private abstract static class BusTimestamp {}
}
