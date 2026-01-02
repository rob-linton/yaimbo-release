#!/bin/bash
# Build backend-go (Go test backend) on Ubuntu 24.04
# Requires: go 1.22+

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$DEPLOY_DIR")"
DIST_DIR="$DEPLOY_DIR/dist"
BACKEND_DIR="$PROJECT_ROOT/fh-test-backend"

echo "Building backend-go..."
echo "  Source: $BACKEND_DIR"
echo "  Output: $DIST_DIR/backend-go"

# Check for go
if ! command -v go &> /dev/null; then
    echo "ERROR: go not found. Install Go 1.22+:"
    echo "  sudo apt install golang-go"
    echo "  or download from https://go.dev/dl/"
    exit 1
fi

# Check if Go backend exists, if not create a simple one
if [ ! -d "$BACKEND_DIR" ] || [ ! -f "$BACKEND_DIR/main.go" ]; then
    echo "Creating Go test backend..."
    mkdir -p "$BACKEND_DIR"

    # Create go.mod
    cat > "$BACKEND_DIR/go.mod" << 'GOMOD'
module fh-test-backend

go 1.22
GOMOD

    # Create main.go
    cat > "$BACKEND_DIR/main.go" << 'GOMAIN'
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"net/http"
	"os"
	"time"
)

func main() {
	port := flag.Int("port", 8001, "Port to listen on")
	name := flag.String("name", "backend", "Server name for identification")
	flag.Parse()

	mux := http.NewServeMux()

	// Health check endpoint
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{
			"status": "healthy",
			"server": *name,
			"time":   time.Now().UTC().Format(time.RFC3339),
		})
	})

	// Ping endpoint
	mux.HandleFunc("/ping", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, "pong from %s", *name)
	})

	// Info endpoint
	mux.HandleFunc("/info", func(w http.ResponseWriter, r *http.Request) {
		hostname, _ := os.Hostname()
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{
			"server":   *name,
			"hostname": hostname,
			"port":     *port,
			"time":     time.Now().UTC().Format(time.RFC3339),
		})
	})

	// Echo endpoint - returns request details
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]interface{}{
			"server":  *name,
			"method":  r.Method,
			"path":    r.URL.Path,
			"query":   r.URL.RawQuery,
			"headers": r.Header,
			"host":    r.Host,
			"time":    time.Now().UTC().Format(time.RFC3339),
		})
	})

	addr := fmt.Sprintf(":%d", *port)
	log.Printf("%s listening on %s", *name, addr)
	log.Fatal(http.ListenAndServe(addr, mux))
}
GOMAIN
fi

cd "$BACKEND_DIR"

# Build static binary (no CGO for smaller container)
echo "Building static binary..."
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -ldflags="-s -w" -o backend-go .

# Copy binary to dist
mkdir -p "$DIST_DIR"
cp backend-go "$DIST_DIR/backend-go"

# Cleanup
rm -f backend-go

echo "backend-go built successfully!"
ls -la "$DIST_DIR/backend-go"
