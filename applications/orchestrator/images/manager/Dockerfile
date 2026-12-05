ARG GO_IMAGE=golang:1.24.13-bookworm@sha256:1a6d4452c65dea36aac2e2d606b01b4a029ec90cc1ae53890540ce6173ea77ac
FROM --platform=$BUILDPLATFORM $GO_IMAGE AS build

WORKDIR /src
ENV GOTOOLCHAIN=local

COPY --from=app_source go.mod go.sum* ./
RUN go mod download

COPY --from=app_source . .
ARG TARGETOS
ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS="$TARGETOS" GOARCH="$TARGETARCH" \
    go build -mod=readonly -buildvcs=false -trimpath -ldflags="-s -w" -o /out/manager ./cmd/manager

FROM scratch

COPY --from=build /out/manager /usr/local/bin/manager
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/manager"]
CMD ["-listen", "0.0.0.0:8080"]
