FROM eclipse-temurin:17-jdk AS compiler
WORKDIR /app
COPY . .
RUN ./mvnw -DskipTests package

FROM eclipse-temurin:17-jre
WORKDIR /app
RUN useradd user1
USER user1
COPY --from=compiler /app/target/*jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
