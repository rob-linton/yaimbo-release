# backend-go Dockerfile
# Minimal distroless container for Go test backend
# Build first: ./deploy/scripts/build-backend-go-ubuntu.sh

FROM gcr.io/distroless/static-debian12

# Copy pre-built static binary
COPY dist/backend-go /backend-go

# Non-root user (distroless includes nonroot user)
USER nonroot:nonroot

EXPOSE 8001

ENTRYPOINT ["/backend-go"]
