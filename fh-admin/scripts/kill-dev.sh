#!/bin/bash
# Kill all FrontHouse dev servers

echo "Killing dev servers..."

# Kill Flutter dev server
pkill -f "flutter run" 2>/dev/null
pkill -f "dartvm.*3000" 2>/dev/null

# Kill fh-admin backend
pkill -f "dart run bin/server.dart" 2>/dev/null

# Kill any process on dev ports
for port in 3000 8888; do
    pid=$(lsof -ti :$port 2>/dev/null)
    if [ -n "$pid" ]; then
        kill -9 $pid 2>/dev/null
        echo "Killed process on port $port"
    fi
done

sleep 1

# Verify
if lsof -i :3000 -i :8888 >/dev/null 2>&1; then
    echo "Warning: Some processes still running"
    lsof -i :3000 -i :8888 2>/dev/null
else
    echo "All dev servers stopped"
fi
