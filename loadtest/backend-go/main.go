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

	"github.com/gorilla/websocket"
)

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool {
		return true // Allow all origins for testing
	},
}

var serverName string
var serverPort int

func main() {
	port := flag.Int("port", 8081, "Port to listen on")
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

	// WebSocket echo endpoint
	http.HandleFunc("/ws", handleWebSocket)

	// WebSocket hold endpoint (keeps connection alive)
	http.HandleFunc("/ws/hold", handleWebSocketHold)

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

// handleWebSocket echoes messages back with server info
func handleWebSocket(w http.ResponseWriter, r *http.Request) {
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("[WebSocket] Upgrade error: %v", err)
		return
	}
	defer conn.Close()

	log.Printf("[WebSocket] Client connected to /ws")

	for {
		messageType, message, err := conn.ReadMessage()
		if err != nil {
			if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway, websocket.CloseNormalClosure) {
				log.Printf("[WebSocket] Read error: %v", err)
			}
			break
		}

		log.Printf("[WebSocket] Received: %s", message)

		// Echo back with server info
		response := fmt.Sprintf("echo from %s: %s", serverName, message)
		if err := conn.WriteMessage(messageType, []byte(response)); err != nil {
			log.Printf("[WebSocket] Write error: %v", err)
			break
		}
	}

	log.Printf("[WebSocket] Client disconnected from /ws")
}

// handleWebSocketHold keeps connection alive for testing gauges
func handleWebSocketHold(w http.ResponseWriter, r *http.Request) {
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("[WebSocket] Hold upgrade error: %v", err)
		return
	}
	defer conn.Close()

	log.Printf("[WebSocket] Hold connection opened")

	for {
		messageType, message, err := conn.ReadMessage()
		if err != nil {
			if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway, websocket.CloseNormalClosure) {
				log.Printf("[WebSocket] Hold read error: %v", err)
			}
			break
		}

		// Respond to ping messages
		if string(message) == "ping" {
			response := fmt.Sprintf("pong from %s", serverName)
			if err := conn.WriteMessage(messageType, []byte(response)); err != nil {
				log.Printf("[WebSocket] Hold write error: %v", err)
				break
			}
		}
	}

	log.Printf("[WebSocket] Hold connection closed")
}
