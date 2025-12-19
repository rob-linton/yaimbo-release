-- mixed.lua - Mixed workload script for wrk2
--
-- Usage: wrk2 -t8 -c400 -d60s -R10000 -s mixed.lua http://localhost:8080
--
-- Simulates realistic traffic distribution across multiple endpoints

-- Paths with weights (more common paths appear multiple times)
local paths = {
    "/health", "/health", "/health",    -- 30% - Health checks
    "/ping", "/ping",                   -- 20% - Ping
    "/",                                -- 10% - Root
    "/api/test",                        -- 10% - API
    "/api/v1/users",                    -- 10% - Users API
    "/api/v1/data",                     -- 10% - Data API
    "/info"                             -- 10% - Info
}

-- Methods with weights (mostly GET)
local methods = {
    "GET", "GET", "GET", "GET", "GET", "GET", "GET", "GET",  -- 80% GET
    "POST", "POST"                                            -- 20% POST
}

-- Request counter for logging
local counter = 0

-- Initialize random seed
math.randomseed(os.time())

-- Request function called for each request
request = function()
    local path = paths[math.random(#paths)]
    local method = methods[math.random(#methods)]
    local headers = {
        ["Host"] = "api.test.local"
    }

    -- Add body for POST requests
    local body = nil
    if method == "POST" then
        body = '{"test": "data", "timestamp": ' .. os.time() .. '}'
        headers["Content-Type"] = "application/json"
    end

    counter = counter + 1

    return wrk.format(method, path, headers, body)
end

-- Response function to track custom metrics (optional)
response = function(status, headers, body)
    -- Can add custom response handling here if needed
end

-- Done function called at the end
done = function(summary, latency, requests)
    io.write("\n")
    io.write("Custom Mixed Workload Summary:\n")
    io.write(string.format("  Total Requests: %d\n", counter))
    io.write(string.format("  Path Distribution: /health(30%%), /ping(20%%), others(50%%)\n"))
    io.write(string.format("  Method Distribution: GET(80%%), POST(20%%)\n"))
end
