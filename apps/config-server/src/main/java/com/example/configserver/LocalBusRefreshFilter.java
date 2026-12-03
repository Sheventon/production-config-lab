package com.example.configserver;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

@Component
class LocalBusRefreshFilter extends OncePerRequestFilter {
    private static final String REFRESH_PATH = "/actuator/busrefresh/production-config-demo:**";
    private final byte[] authorization;

    LocalBusRefreshFilter(@Value("${lab.operator-token}") String token) {
        if (token.isBlank()) {
            throw new IllegalArgumentException("Operator token is required");
        }
        authorization = ("Bearer " + token).getBytes(StandardCharsets.UTF_8);
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        if (!request.getRequestURI().startsWith("/actuator/busrefresh")) {
            chain.doFilter(request, response);
            return;
        }
        boolean local = switch (request.getRemoteAddr()) {
            case "127.0.0.1", "::1", "0:0:0:0:0:0:0:1" -> true;
            default -> false;
        };
        if (!local) {
            response.sendError(HttpServletResponse.SC_FORBIDDEN);
            return;
        }
        String header = request.getHeader("Authorization");
        if (header == null || !MessageDigest.isEqual(authorization, header.getBytes(StandardCharsets.UTF_8))) {
            response.sendError(HttpServletResponse.SC_UNAUTHORIZED);
            return;
        }
        if (!REFRESH_PATH.equals(request.getRequestURI()) || !"POST".equals(request.getMethod())) {
            response.sendError(HttpServletResponse.SC_FORBIDDEN);
            return;
        }
        chain.doFilter(request, response);
    }
}
