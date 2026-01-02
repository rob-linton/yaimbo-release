# backend-go Dockerfile (multi-stage build)
# Works on any host OS with Docker (macOS, Linux, etc.)

# Stage 1: Build
FROM golang:1.22-alpine AS builder

WORKDIR /build
COPY fh-test-backend/ .
RUN CGO_ENABLED=0 go build -ldflags="-s -w" -o backend-go .

# Stage 2: Runtime (minimal distroless image)
FROM gcr.io/distroless/static-debian12

# Copy binary from builder
COPY --from=builder /build/backend-go /backend-go

# Non-root user (distroless includes nonroot user)
USER nonroot:nonroot

EXPOSE 8001

ENTRYPOINT ["/backend-go"]
