-- mixed.lua - wrk2 workload script for mixed traffic simulation
--
-- This script generates a realistic traffic distribution across
-- multiple endpoints with varying methods and request sizes.
--
-- Usage:
--   wrk2 -t8 -c400 -d60s -R10000 -s mixed.lua http://endpoint:port

-- Request paths and their weights
local paths = {
    { path = "/health", weight = 30 },
    { path = "/ping", weight = 20 },
    { path = "/", weight = 10 },
    { path = "/api/users?page=1&limit=10", weight = 10 },
    { path = "/api/products?category=all", weight = 10 },
    { path = "/api/search?q=test", weight = 10 },
    { path = "/info", weight = 10 }
}

-- Methods and their weights
local methods = {
    { method = "GET", weight = 80 },
    { method = "POST", weight = 20 }
}

-- Request counter
local request_counter = 0

-- Calculate total weights
local total_path_weight = 0
local total_method_weight = 0

for _, p in ipairs(paths) do
    total_path_weight = total_path_weight + p.weight
end

for _, m in ipairs(methods) do
    total_method_weight = total_method_weight + m.weight
end

-- Select item based on weight
function weighted_select(items, total_weight)
    local r = math.random(1, total_weight)
    local cumulative = 0
    for _, item in ipairs(items) do
        cumulative = cumulative + item.weight
        if r <= cumulative then
            return item
        end
    end
    return items[#items]
end

-- Setup function (called once per thread)
function setup(thread)
    math.randomseed(os.time() + thread.id)
end

-- Request function (called for each request)
function request()
    request_counter = request_counter + 1

    -- Select path
    local path_entry = weighted_select(paths, total_path_weight)
    local path = path_entry.path

    -- Select method
    local method_entry = weighted_select(methods, total_method_weight)
    local method = method_entry.method

    -- Build request
    local headers = {
        ["Content-Type"] = "application/json",
        ["Accept"] = "application/json",
        ["X-Request-ID"] = string.format("test-%d-%d", os.time(), request_counter)
    }

    -- Add body for POST requests
    local body = nil
    if method == "POST" then
        body = '{"test": true, "timestamp": ' .. os.time() .. '}'
        headers["Content-Length"] = tostring(#body)
    end

    return wrk.format(method, path, headers, body)
end

-- Response function (called for each response)
function response(status, headers, body)
    -- Track status codes if needed
    -- This is called for every response, so keep it lightweight
end

-- Done function (called at end of test)
function done(summary, latency, requests)
    io.write("\n--- Mixed Workload Summary ---\n")
    io.write(string.format("Total requests: %d\n", summary.requests))
    io.write(string.format("Duration: %.2fs\n", summary.duration / 1000000))
    io.write(string.format("Requests/sec: %.2f\n", summary.requests / (summary.duration / 1000000)))

    if summary.errors.connect > 0 then
        io.write(string.format("Connection errors: %d\n", summary.errors.connect))
    end
    if summary.errors.read > 0 then
        io.write(string.format("Read errors: %d\n", summary.errors.read))
    end
    if summary.errors.write > 0 then
        io.write(string.format("Write errors: %d\n", summary.errors.write))
    end
    if summary.errors.status > 0 then
        io.write(string.format("HTTP errors: %d\n", summary.errors.status))
    end
end
