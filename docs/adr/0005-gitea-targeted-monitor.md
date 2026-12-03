# ADR 0005 · Targeted Gitea notification через стандартный Config Monitor

Историческое решение, заменено [ADR 0006](0006-github-manual-bus.md) по явному указанию пользователя 2 декабря 2026. Указанный ниже код удалён, Gitea/Monitor/webhook не входят в текущую поставку. Историческая evidence сохраняется.

Этап 05. Штатный GiteaPropertyPathNotificationExtractor 5.0.6 возвращает application.yml для любого Gitea push. Тест на фактическом GA JAR подтверждает broadcast даже для чужого repository/ref. Первичный исходник подтверждает этот алгоритм. [Gitea extractor 5.0.6](https://raw.githubusercontent.com/spring-cloud/spring-cloud-config/v5.0.6/spring-cloud-config-monitor/src/main/java/org/springframework/cloud/config/monitor/GiteaPropertyPathNotificationExtractor.java)

В Config Server добавлен небольшой PropertyPathNotificationExtractor с высоким order. Он принимает push только lab-operator/config-demo, refs/heads/main и наличие production-config-demo-prod.yml среди added/modified/removed. Чужое событие возвращает явно пустой список путей, исключая fallback к широкому native extractor. Обрабатываются ограниченные списки commits/paths.

Подпись raw body по-прежнему проверяет штатный GiteaWebhookRequestValidator с Secret-backed HMAC-SHA256. Тесты принимают действительную подпись и отклоняют изменённое тело/неверную подпись. Endpoint /monitor, PropertyPathEndpoint, публикация RefreshRemoteApplicationEvent и RabbitMQ/Cloud Bus остаются стандартными.

Разрешённый файл преобразуется в логический notification path production-config-demo.yml. Monitor max-dashes=1 и max-paths=1 дают ровно production-config-demo:** вместо набора догадок по dash-separated имени с профилем. JSON ответа /monitor должен содержать только production-config-demo. Это проверяет реальная Gitea delivery вместе с event UUID сервера и обеих JVM. Путь не заменяет HTTP fetch Config Client — оба экземпляра сами читают профиль prod из private Git backend через Config Server.

Busrefresh применяется только в отдельной проверке пропущенного webhook. Busenv не используется.
