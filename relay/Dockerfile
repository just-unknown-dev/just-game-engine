# docker build -t relay . && docker run -p 8787:8787 -e RELAY_KEY=... relay
FROM dart:stable AS build
WORKDIR /app
COPY . .
RUN dart pub get && dart compile exe bin/relay.dart -o relay

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /app/relay /relay
EXPOSE 8787
CMD ["/relay"]
