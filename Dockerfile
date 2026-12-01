FROM eclipse-temurin:17-jdk  AS COMPILER
WORKDIR /app
COPY pom.xml mvnw ./
COPY .mvn .mvn
RUN  ./mvnw dependency:go-offline
COPY src src 
RUN ./mvnw package -DskipTests

FROM eclipse-temurin:17-jre
WORKDIR /app
RUN useradd user1
USER user1
COPY --from=COMPILER /app/target/*.jar app.jar
EXPOSE 8080
ENTRYPOINT [ "java", "-jar", "app.jar"]
