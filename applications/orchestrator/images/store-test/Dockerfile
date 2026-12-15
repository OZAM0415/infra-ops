ARG GO_IMAGE=golang:1.24.13-bookworm@sha256:1a6d4452c65dea36aac2e2d606b01b4a029ec90cc1ae53890540ce6173ea77ac

# Both stages use the target platform so the image can run Go tests with CGO.
FROM $GO_IMAGE AS build

ENV GOTOOLCHAIN=local
WORKDIR /workspace

COPY --from=app_source . .
RUN CGO_ENABLED=0 go build -mod=readonly -buildvcs=false -trimpath -ldflags="-s -w" \
        -o /out/storectl ./cmd/storectl \
    && rm -rf .github .codex \
    && chmod -R a+rX .

FROM $GO_IMAGE

ARG GO_IMAGE
LABEL org.opencontainers.image.base.name="$GO_IMAGE"

ENV GOTOOLCHAIN=local \
    HOME=/test \
    GOCACHE=/test/.cache/go-build \
    GOMODCACHE=/test/.cache/go-mod \
    TMPDIR=/test/tmp

WORKDIR /workspace
COPY --from=build /workspace/ ./
COPY --from=build /out/storectl /usr/local/bin/storectl
RUN install -d -o 65532 -g 65532 -m 0755 /test /test/tmp /test/results
USER 65532:65532
CMD ["bash"]
