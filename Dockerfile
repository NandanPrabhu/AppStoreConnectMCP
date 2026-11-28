# ---- Build ----
FROM swift:5.10-jammy AS build
WORKDIR /build
COPY Package.swift Package.resolved* ./
RUN swift package resolve
COPY Sources ./Sources
RUN swift build -c release --static-swift-stdlib \
 && cp "$(swift build -c release --show-bin-path)/App" /build/App

# ---- Run ----
FROM ubuntu:jammy
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libcurl4 libxml2 tzdata \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 mcp
COPY --from=build /build/App /usr/local/bin/App
USER mcp
ENV HOST=0.0.0.0 PORT=8080 MCP_CALL_LOG=off
EXPOSE 8080
# Needs MCP_AUTH_TOKEN, ASC_KEY_ID, ASC_ISSUER_ID and ASC_PRIVATE_KEY (PEM contents) at runtime.
ENTRYPOINT ["/usr/local/bin/App"]
CMD ["serve", "--env", "production"]
