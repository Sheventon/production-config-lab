# ADR 0003 · Одновременный первый старт Liquibase

Предложено сохранить существующий LiquibaseStartupConfiguration. Предыдущая реализация столкнулась с гонкой создания служебных таблиц Liquibase при первом старте двух JVM. Новый changelog orders/flags должен выдержать тот же сценарий.

Одна транзакция на отдельном JDBC-соединении удерживает pg_advisory_xact_lock с конечным lock_timeout, пока штатный SpringLiquibase выполняет migration на другом соединении. Завершение внешней транзакции освобождает lock, включая ошибку. Учесть два соединения на старте и общий startup budget. После Liquibase Hibernate выполняет ddl-auto=validate. При обычной фоновой обработке используется самостоятельный row-level claim. [PostgreSQL advisory locks](https://www.postgresql.org/docs/16/explicit-locking.html#ADVISORY-LOCKS)

Этапы 02/03. Одновременно запустить две JVM на пустой business schema. Проверить Ready без повторного старта, одну историю каждого changeset, одну исходную строку флага на этапе 06, затем повторный запуск на заполненной схеме с сохранением orders. Для уже применённых исторических changeset сохранить checksums и данные. Проверки v3.0 — NOT RUN.
