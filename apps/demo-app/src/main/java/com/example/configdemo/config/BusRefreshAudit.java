package com.example.configdemo.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cloud.bus.ServiceMatcher;
import org.springframework.cloud.bus.event.RefreshRemoteApplicationEvent;
import org.springframework.context.annotation.Profile;
import org.springframework.context.event.EventListener;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;

@Component
@Profile("prod")
class BusRefreshAudit {

    private static final Logger log = LoggerFactory.getLogger(BusRefreshAudit.class);
    private final ServiceMatcher matcher;

    BusRefreshAudit(ServiceMatcher matcher) {
        this.matcher = matcher;
    }

    @EventListener
    @Order(Ordered.HIGHEST_PRECEDENCE)
    void received(RefreshRemoteApplicationEvent event) {
        if (matcher.isForSelf(event)) {
            log.info("Bus refresh received eventId={} destination={} origin={}",
                    event.getId(), event.getDestinationService(), event.getOriginService());
        }
    }
}
