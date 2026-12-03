package com.example.configserver;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cloud.bus.event.RefreshRemoteApplicationEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

@Component
class RefreshAudit {

    private static final Logger log = LoggerFactory.getLogger(RefreshAudit.class);

    @EventListener
    void published(RefreshRemoteApplicationEvent event) {
        if (event.getOriginService().startsWith("config-server:")) {
            log.info("Config Server refresh eventId={} destination={}", event.getId(), event.getDestinationService());
        }
    }
}
