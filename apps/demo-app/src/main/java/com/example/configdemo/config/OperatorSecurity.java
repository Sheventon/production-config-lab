package com.example.configdemo.config;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.List;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.www.BasicAuthenticationFilter;
import org.springframework.web.filter.OncePerRequestFilter;

@Configuration(proxyBeanMethods = false)
class OperatorSecurity {

    @Bean
    UserDetailsService operatorUsers() {
        // Operator identity comes only from the Secret-backed bearer token.
        return username -> { throw new UsernameNotFoundException("Password authentication is unavailable"); };
    }

    @Bean
    SecurityFilterChain operatorAccess(HttpSecurity http, @Value("${demo.operator-token}") String token)
            throws Exception {
        if (token.isBlank()) {
            throw new IllegalArgumentException("Operator token is required");
        }
        return http
                .csrf(csrf -> csrf.disable())
                .sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .authorizeHttpRequests(access -> access
                        .requestMatchers("/api/**", "/actuator/health", "/actuator/health/**",
                                "/actuator/info", "/actuator/prometheus", "/error").permitAll()
                        .anyRequest().hasRole("OPERATOR"))
                .exceptionHandling(errors -> errors
                        .authenticationEntryPoint((request, response, failure) -> reject(response, 401))
                        .accessDeniedHandler((request, response, failure) -> reject(response, 403)))
                .addFilterBefore(new OperatorTokenFilter(token), BasicAuthenticationFilter.class)
                .build();
    }

    private static void reject(HttpServletResponse response, int status) throws IOException {
        response.setStatus(status);
        response.setContentType("application/json");
        response.getWriter().write(status == 401
                ? "{\"code\":\"UNAUTHORIZED\",\"message\":\"Operator authentication required\"}"
                : "{\"code\":\"FORBIDDEN\",\"message\":\"Access denied\"}");
    }

    private static final class OperatorTokenFilter extends OncePerRequestFilter {

        private final byte[] expected;

        OperatorTokenFilter(String token) {
            expected = ("Bearer " + token).getBytes(StandardCharsets.UTF_8);
        }

        @Override
        protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
                throws ServletException, IOException {
            String header = request.getHeader("Authorization");
            if (header != null && MessageDigest.isEqual(expected, header.getBytes(StandardCharsets.UTF_8))) {
                var authentication = new UsernamePasswordAuthenticationToken("operator", null,
                        List.of(new SimpleGrantedAuthority("ROLE_OPERATOR")));
                SecurityContextHolder.getContext().setAuthentication(authentication);
            }
            chain.doFilter(request, response);
        }
    }
}
