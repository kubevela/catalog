# The migration runner, which an addon's Jobs run around its chart.
FROM --platform=${BUILDPLATFORM:-linux/amd64} golang:1.27.1-alpine3.24@sha256:8a5910f31396cd4d89662f56c68b3ae31d374308270a1c3bd96672ee5ed43414 AS builder
WORKDIR /workspace
COPY go.mod go.sum ./
RUN go mod download

COPY main.go ./
COPY migrate/ migrate/

ARG TARGETARCH
RUN CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} go build -trimpath -ldflags "-s -w" -o migrate-runner .

# No shell: the runner is the only thing an addon's Job runs, as a non-root user.
FROM gcr.io/distroless/static:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5
COPY --from=builder /workspace/migrate-runner /migrate
ENTRYPOINT ["/migrate"]
