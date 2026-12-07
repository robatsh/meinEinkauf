# Build-Kontext ist das Repo-Hauptverzeichnis (siehe compose.yaml).
FROM debian:trixie-slim AS web
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*
RUN curl --fail --silent --show-error --location \
      https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.1-stable.tar.xz \
      -o /tmp/flutter.tar.xz \
    && echo '4ad17fc8462fbcef2ba19ff4a78c0a16b7147fde1add8578e267ea62cdb92678  /tmp/flutter.tar.xz' | sha256sum -c - \
    && tar -xJf /tmp/flutter.tar.xz -C /opt --no-same-owner \
    && rm /tmp/flutter.tar.xz
ENV PATH="/opt/flutter/bin:${PATH}" CI=true PUB_CACHE=/var/cache/pub
WORKDIR /src
COPY shared/pubspec.yaml shared/
COPY shared/lib/ shared/lib/
COPY app/pubspec.yaml app/pubspec.lock app/
WORKDIR /src/app
RUN flutter pub get --enforce-lockfile
COPY app/ ./
RUN flutter build web --release --no-pub --base-href /app/ --no-web-resources-cdn

FROM dart:3.14.2-sdk AS build
WORKDIR /src
COPY shared/pubspec.yaml shared/
COPY server/pubspec.yaml server/pubspec.lock server/
RUN cd server && dart pub get --enforce-lockfile
RUN for package in "${PUB_CACHE:-$HOME/.pub-cache}"/hosted/pub.dev/*/; do \
      for file in "$package"LICENSE* "$package"NOTICE* "$package"COPYING*; do \
        [ -f "$file" ] || continue; \
        name="$(basename "$package")"; \
        install -D -m 0644 "$file" "/licenses/$name/$(basename "$file")" || exit 1; \
      done; \
    done && test -d /licenses
COPY shared/lib/ shared/lib/
COPY server/bin/ server/bin/
COPY server/lib/ server/lib/
RUN cd server && dart compile exe bin/server.dart -o /einkauf-server

FROM debian:trixie-slim
# ca-certificates: Stammzertifikate, um TLS beim Mailserver zu prüfen.
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates libsqlite3-0 \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -m 0700 -o 10001 -g 10001 /data
COPY --from=build /einkauf-server /usr/local/bin/einkauf-server
COPY --from=web /src/app/build/web/ /web/
COPY LICENSE NOTICE /usr/local/share/doc/meineinkauf/
COPY --from=build /licenses/ /usr/local/share/doc/meineinkauf/dart/
ENV EINKAUF_BIND=0.0.0.0 EINKAUF_PORT=8080 EINKAUF_DB=/data/einkauf.sqlite3 \
    EINKAUF_WEB=/web
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/einkauf-server"]
