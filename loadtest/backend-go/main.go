package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"
)

var serverName string
var serverPort int

func main() {
	port := flag.Int("port", 8001, "Port to listen on")
	name := flag.String("name", "backend-1", "Server name for identification")
	flag.Parse()

	serverName = *name
	serverPort = *port

	// Health check endpoint
	http.HandleFunc("/health", handleHealth)

	// Ping endpoint
	http.HandleFunc("/ping", handlePing)

	// Info endpoint
	http.HandleFunc("/info", handleInfo)

	// Error simulation endpoints
	http.HandleFunc("/error/", handleError)

	// Redirect endpoint
	http.HandleFunc("/redirect", handleRedirect)

	// Catch-all echo endpoint
	http.HandleFunc("/", handleEcho)

	addr := fmt.Sprintf(":%d", serverPort)
	log.Printf("Starting %s on %s", serverName, addr)
	log.Fatal(http.ListenAndServe(addr, nil))
}

func handleHealth(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"status":    "ok",
		"server":    serverName,
		"port":      serverPort,
		"timestamp": time.Now().Format(time.RFC3339),
	})
}

func handlePing(w http.ResponseWriter, r *http.Request) {
	fmt.Fprintf(w, "pong from %s\n", serverName)
}

func handleInfo(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"server":    serverName,
		"port":      serverPort,
		"timestamp": time.Now().Format(time.RFC3339),
		"go":        "1.21+",
		"purpose":   "high-performance load test backend",
	})
}

func handleError(w http.ResponseWriter, r *http.Request) {
	// Extract status code from path: /error/500
	path := strings.TrimPrefix(r.URL.Path, "/error/")
	code, err := strconv.Atoi(path)
	if err != nil || code < 100 || code > 599 {
		code = 500
	}

	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(map[string]interface{}{
		"error":  http.StatusText(code),
		"code":   code,
		"server": serverName,
	})
}

func handleRedirect(w http.ResponseWriter, r *http.Request) {
	// Randomly choose 301 or 302
	code := 301
	if time.Now().UnixNano()%2 == 0 {
		code = 302
	}
	http.Redirect(w, r, "/health", code)
}

func handleEcho(w http.ResponseWriter, r *http.Request) {
	// Build headers map
	headers := make(map[string]string)
	for name, values := range r.Header {
		headers[name] = strings.Join(values, ", ")
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]interface{}{
		"server": serverName,
		"request": map[string]interface{}{
			"method":  r.Method,
			"path":    r.URL.Path,
			"query":   r.URL.RawQuery,
			"host":    r.Host,
			"headers": headers,
		},
		"timestamp": time.Now().Format(time.RFC3339),
	})
}
