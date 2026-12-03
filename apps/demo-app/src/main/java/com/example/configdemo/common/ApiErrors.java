package com.example.configdemo.common;

import jakarta.validation.ConstraintViolationException;
import org.springframework.dao.DataAccessException;
import org.springframework.transaction.TransactionException;
import org.springframework.boot.webmvc.error.ErrorController;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.HandlerMethodValidationException;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.web.servlet.NoHandlerFoundException;
import org.springframework.web.servlet.resource.NoResourceFoundException;
import org.springframework.web.bind.ServletRequestBindingException;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import jakarta.servlet.RequestDispatcher;
import jakarta.servlet.http.HttpServletRequest;

@RestControllerAdvice
@RestController
class ApiErrors implements ErrorController {

    record ErrorBody(String code, String message) {}

    @ExceptionHandler({MethodArgumentNotValidException.class, HandlerMethodValidationException.class,
            ConstraintViolationException.class, ServletRequestBindingException.class,
            MethodArgumentTypeMismatchException.class, HttpMessageNotReadableException.class})
    ResponseEntity<ErrorBody> invalidRequest() {
        return error(400);
    }

    @ExceptionHandler({NoResourceFoundException.class, NoHandlerFoundException.class})
    ResponseEntity<ErrorBody> missingResource() {
        return error(404);
    }

    @ExceptionHandler(ResponseStatusException.class)
    ResponseEntity<ErrorBody> rejected(ResponseStatusException failure) {
        return error(failure.getStatusCode().value());
    }

    @ExceptionHandler({DataAccessException.class, TransactionException.class})
    ResponseEntity<ErrorBody> databaseUnavailable() {
        return error(503);
    }

    @RequestMapping("/error")
    ResponseEntity<ErrorBody> servletError(HttpServletRequest request) {
        var status = request.getAttribute(RequestDispatcher.ERROR_STATUS_CODE);
        return error(status instanceof Integer code ? code : 500);
    }

    private ResponseEntity<ErrorBody> error(int status) {
        var body = switch (status) {
            case 400 -> new ErrorBody("INVALID_REQUEST", "Request validation failed");
            case 403 -> new ErrorBody("FORBIDDEN", "Access denied");
            case 404 -> new ErrorBody("NOT_FOUND", "Resource not found");
            case 503 -> new ErrorBody("DEPENDENCY_UNAVAILABLE", "Dependency is temporarily unavailable");
            case 429 -> new ErrorBody("WORKLOAD_BUSY", "Workload capacity is temporarily exhausted");
            default -> new ErrorBody("REQUEST_FAILED", "Request could not be completed");
        };
        return ResponseEntity.status(status).body(body);
    }
}
