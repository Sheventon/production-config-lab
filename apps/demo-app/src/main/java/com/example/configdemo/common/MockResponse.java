package com.example.configdemo.common;

import java.io.IOException;

import feign.Response;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.json.JsonMapper;

public final class MockResponse {

    private static final int MAX_BODY_BYTES = 4096;

    private MockResponse() {
    }

    public static boolean hasField(Response response, JsonMapper json, String field, String expected)
            throws IOException {
        if (response.body() == null) {
            return false;
        }
        var bytes = response.body().asInputStream().readNBytes(MAX_BODY_BYTES + 1);
        if (bytes.length > MAX_BODY_BYTES) {
            return false;
        }
        try {
            var body = json.readTree(bytes);
            return body != null && expected.equals(body.path(field).asString());
        } catch (JacksonException malformedBody) {
            return false;
        }
    }
}
