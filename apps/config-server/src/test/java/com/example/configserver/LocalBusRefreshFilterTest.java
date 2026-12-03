package com.example.configserver;

import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.mock.web.MockFilterChain;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

import static org.assertj.core.api.Assertions.assertThat;

class LocalBusRefreshFilterTest {
    private static final String PATH = "/actuator/busrefresh/production-config-demo:**";
    private final LocalBusRefreshFilter filter = new LocalBusRefreshFilter("test-operator-token");

    @ParameterizedTest
    @CsvSource({"127.0.0.1", "::1", "0:0:0:0:0:0:0:1"})
    @DisplayName("Локальный оператор с токеном запускает только адресный POST Bus Refresh")
    void permitsLocalOperator(String address) throws Exception {
        var request = request(address, PATH);
        request.addHeader("Authorization", "Bearer test-operator-token");
        var chain = new MockFilterChain();
        filter.doFilter(request, new MockHttpServletResponse(), chain);
        assertThat(chain.getRequest()).isSameAs(request);
    }

    @ParameterizedTest
    @CsvSource({"127.0.0.1,missing,401", "127.0.0.1,wrong,401", "10.244.1.5,valid,403"})
    @DisplayName("Управляющий endpoint отклоняет отсутствие токена, неверный токен и сетевой доступ")
    void rejectsUnauthorizedRefresh(String address, String token, int status) throws Exception {
        var request = request(address, PATH);
        if (!token.equals("missing")) {
            request.addHeader("Authorization", "Bearer " + (token.equals("valid") ? "test-operator-token" : "wrong"));
        }
        var response = new MockHttpServletResponse();
        var chain = new MockFilterChain();
        filter.doFilter(request, response, chain);
        assertThat(response.getStatus()).isEqualTo(status);
        assertThat(chain.getRequest()).isNull();
    }

    @ParameterizedTest
    @CsvSource({"POST,/actuator/busrefresh", "POST,/actuator/busrefresh/other:**", "GET,/actuator/busrefresh/production-config-demo:**"})
    @DisplayName("Даже локальный оператор не может выполнить широкий refresh или использовать иной метод")
    void restrictsTarget(String method, String path) throws Exception {
        var request = request("127.0.0.1", path);
        request.setMethod(method);
        request.addHeader("Authorization", "Bearer test-operator-token");
        var response = new MockHttpServletResponse();
        filter.doFilter(request, response, new MockFilterChain());
        assertThat(response.getStatus()).isEqualTo(403);
    }

    @Test
    @DisplayName("Публичная liveness проба не требует операторского токена")
    void permitsProbe() throws Exception {
        var request = request("10.244.1.5", "/actuator/health/liveness");
        var chain = new MockFilterChain();
        filter.doFilter(request, new MockHttpServletResponse(), chain);
        assertThat(chain.getRequest()).isSameAs(request);
    }

    private MockHttpServletRequest request(String address, String path) {
        var request = new MockHttpServletRequest("POST", path);
        request.setRemoteAddr(address);
        return request;
    }
}
