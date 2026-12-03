FROM eclipse-temurin:25.0.4.1_1-jre-noble@sha256:ce8543ddd3070ccbeaac2106a74c9387ddeb8d47a1c43348345715c1ef245c7f
ENV XDG_CONFIG_HOME=/tmp/.config
WORKDIR /app
COPY --chown=10001:10001 apps/config-server/build/libs/config-server.jar app.jar
USER 10001:10001
EXPOSE 8888
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
