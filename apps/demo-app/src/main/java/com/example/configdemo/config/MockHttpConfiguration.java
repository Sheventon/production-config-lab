package com.example.configdemo.config;

import feign.Client;
import feign.Retryer;
import feign.hc5.ApacheHttp5Client;
import org.apache.hc.client5.http.config.RequestConfig;
import org.apache.hc.client5.http.impl.classic.CloseableHttpClient;
import org.apache.hc.client5.http.impl.classic.HttpClients;
import org.apache.hc.client5.http.impl.io.PoolingHttpClientConnectionManagerBuilder;
import org.apache.hc.core5.util.Timeout;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration(proxyBeanMethods = false)
class MockHttpConfiguration {

    @Bean
    CloseableHttpClient mockHttpTransport() {
        // The lab can offer eight slow operations per second. Size the pool for their overlap.
        var connections = PoolingHttpClientConnectionManagerBuilder.create()
                .setMaxConnTotal(96)
                .setMaxConnPerRoute(96)
                .build();
        return HttpClients.custom()
                .setConnectionManager(connections)
                .disableAutomaticRetries()
                .disableRedirectHandling()
                .disableAuthCaching()
                .setDefaultRequestConfig(RequestConfig.custom()
                        .setAuthenticationEnabled(false)
                        .setConnectionRequestTimeout(Timeout.ofMilliseconds(500))
                        .build())
                .build();
    }

    @Bean
    Retryer mockFeignRetryer() {
        return Retryer.NEVER_RETRY;
    }

    @Bean
    Client mockFeignTransport(CloseableHttpClient transport) {
        return new ApacheHttp5Client(transport);
    }
}
