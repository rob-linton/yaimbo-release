#!/bin/bash
#
# Initialize bot protection signature database
# This script populates the global bot signatures used by fh-client
#
# Usage:
#   ./init-bot-signatures.sh                              # localhost
#   ./init-bot-signatures.sh redis://host:6379            # remote
#   ./init-bot-signatures.sh redis://:password@host:6379  # with auth
#

REDIS_URL="${1:-redis://127.0.0.1:6379}"

# Extract host and port from URL
if [[ "$REDIS_URL" =~ redis://([^@]*@)?([^:/]+):?([0-9]*) ]]; then
  REDIS_AUTH="${BASH_REMATCH[1]%@}"
  REDIS_HOST="${BASH_REMATCH[2]}"
  REDIS_PORT="${BASH_REMATCH[3]:-6379}"
else
  echo "Invalid Redis URL: $REDIS_URL"
  exit 1
fi

# Build redis-cli command with optional auth
if [ -n "$REDIS_AUTH" ]; then
  # Handle password with colon prefix (redis://:password@host:port)
  REDIS_PASS="${REDIS_AUTH#:}"
  REDIS_CMD="redis-cli -h $REDIS_HOST -p $REDIS_PORT -a $REDIS_PASS --no-auth-warning"
else
  REDIS_CMD="redis-cli -h $REDIS_HOST -p $REDIS_PORT"
fi

echo "Initializing bot protection signatures in Redis at $REDIS_HOST:$REDIS_PORT..."

# ============================================================================
# Category: credential_probing
# Blocks requests for sensitive configuration files
# Performance: Low (path prefix matching)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:credential_probing \
  name "Credential/Secret Probing" \
  description "Blocks requests for sensitive config files like .env, .git/config, wp-config.php" \
  performance "low" \
  path_patterns '["/.env", "/.env.local", "/.env.production", "/.env.backup", "/.git/config", "/.git/HEAD", "/.git/objects/*", "/wp-config.php", "/wp-config.php.bak", "/wp-config.php.old", "/config.json", "/config.php", "/config.yaml", "/config.yml", "/.aws/credentials", "/.ssh/id_rsa", "/.ssh/authorized_keys", "/.npmrc", "/.docker/config.json", "/sftp-config.json", "/.vscode/sftp.json", "/application.properties", "/application.yml", "/database.yml", "/secrets.json", "/credentials.json", "/.htpasswd", "/.htaccess"]'

echo "  Added: credential_probing"

# ============================================================================
# Category: security_scanners
# Blocks known vulnerability scanning tools
# Performance: Low (UA glob matching)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:security_scanners \
  name "Security Scanners" \
  description "Blocks known vulnerability scanners like Nmap, zgrab, Censys" \
  performance "low" \
  ua_patterns '["*Nmap*", "*nmap*", "*zgrab*", "*masscan*", "*Censys*", "*censys*", "*Expanse*", "*expanse*", "*l9explore*", "*l9tcpid*", "*InternetMeasurement*", "*Nuclei*", "*nuclei*", "*scaninfo*", "*netcraft*", "*qualys*", "*Acunetix*"]'

echo "  Added: security_scanners"

# ============================================================================
# Category: headless_browsers
# Blocks headless browsers and automation tools
# Performance: Low (UA glob matching)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:headless_browsers \
  name "Headless Browsers" \
  description "Blocks HeadlessChrome, PhantomJS, and requests with empty User-Agent" \
  performance "low" \
  ua_patterns '["*HeadlessChrome*", "*PhantomJS*", "*Selenium*", "*WebDriver*", "*puppeteer*", "*playwright*"]' \
  header_rules '["!User-Agent"]'

echo "  Added: headless_browsers"

# ============================================================================
# Category: bot_frameworks
# Blocks common bot/scraping frameworks
# Performance: Medium (may cause false positives for legitimate API clients)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:bot_frameworks \
  name "Bot Frameworks" \
  description "Blocks common HTTP libraries used for scraping. May block legitimate API clients." \
  performance "medium" \
  ua_patterns '["python-requests/*", "python-urllib/*", "aiohttp/*", "Go-http-client/*", "curl/*", "wget/*", "libwww-perl/*", "Ruby", "Java/*", "Apache-HttpClient/*", "okhttp/*", "axios/*", "node-fetch/*", "got/*", "*scrapy*", "*Scrapy*"]'

echo "  Added: bot_frameworks"

# ============================================================================
# Category: phpunit_rce
# Blocks PHPUnit RCE exploit attempts (CVE-2017-9841)
# Performance: Low (single path pattern)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:phpunit_rce \
  name "PHPUnit RCE (CVE-2017-9841)" \
  description "Blocks eval-stdin.php exploit path used in PHPUnit RCE attacks" \
  performance "low" \
  path_patterns '["*eval-stdin.php*", "*phpunit*", "/vendor/phpunit/*"]'

echo "  Added: phpunit_rce"

# ============================================================================
# Category: wordpress_attacks
# Blocks WordPress-specific attack patterns
# Performance: Medium (multiple path patterns)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:wordpress_attacks \
  name "WordPress Attacks" \
  description "Blocks WordPress login brute force, admin probing, and plugin exploits" \
  performance "medium" \
  path_patterns '["/wp-login.php", "/wp-admin/*", "/xmlrpc.php", "/wp-includes/wlwmanifest.xml", "/wp-json/*", "/wp-content/plugins/*", "/wp-content/uploads/*", "/wp-config.php*", "/wordpress/*", "/.well-known/acme-challenge/../../../wp-config.php"]'

echo "  Added: wordpress_attacks"

# ============================================================================
# Category: path_traversal
# Blocks path traversal attack attempts
# Performance: High (regex matching required)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:path_traversal \
  name "Path Traversal" \
  description "Blocks directory traversal attempts like ../, /etc/passwd" \
  performance "high" \
  path_patterns '["*../*", "*..;/*", "*/etc/passwd*", "*/etc/shadow*", "*/proc/self/*", "*%2e%2e%2f*", "*%2e%2e/*", "*..%2f*", "*%252e%252e%252f*", "*/windows/system32/*", "*\\..\\*"]'

echo "  Added: path_traversal"

# ============================================================================
# Category: api_discovery
# Blocks API/endpoint discovery probing
# Performance: Low (path prefix matching)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:api_discovery \
  name "API/Endpoint Discovery" \
  description "Blocks probing for common API endpoints like actuator, swagger, metrics" \
  performance "low" \
  path_patterns '["/actuator", "/actuator/*", "/swagger", "/swagger-ui/*", "/swagger.json", "/api-docs", "/api-docs/*", "/prometheus", "/prometheus/*", "/metrics", "/graphql", "/graphiql", "/.well-known/*", "/server-status", "/server-info", "/info", "/health", "/debug/*", "/trace", "/heapdump", "/threaddump", "/mappings", "/configprops", "/beans", "/auditevents"]'

echo "  Added: api_discovery"

# ============================================================================
# Category: admin_probing
# Blocks admin panel discovery attempts
# Performance: Medium (many path patterns)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:admin_probing \
  name "Admin Panel Discovery" \
  description "Blocks probing for admin panels, login pages, and management interfaces" \
  performance "medium" \
  path_patterns '["/admin", "/admin/*", "/administrator", "/administrator/*", "/login", "/login.php", "/signin", "/phpmyadmin", "/phpmyadmin/*", "/pma", "/myadmin", "/mysql", "/dbadmin", "/manager", "/manager/*", "/console", "/console/*", "/admin.php", "/admincp", "/cpanel", "/webadmin", "/siteadmin", "/backend", "/control", "/controlpanel", "/dashboard", "/panel"]'

echo "  Added: admin_probing"

# ============================================================================
# Category: iot_device_probing
# Blocks IoT/network device exploit attempts
# Performance: Low (specific path patterns)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:iot_device_probing \
  name "Network/IoT Device Probing" \
  description "Blocks probing for routers, cameras, and IoT device vulnerabilities" \
  performance "low" \
  path_patterns '["/sdk", "/sdk/*", "/HNAP1", "/HNAP1/*", "/hnap1", "/hnap1/*", "/evox/*", "/webui", "/webui/*", "/cgi-bin/*", "/setup.cgi", "/dnscfg.cgi", "/debug.cgi", "/goform/*", "/rom-0", "/currentsetting.htm", "/GponForm/*", "/boaform/*", "/tmUnblock.cgi", "/PSIA/*", "/ISAPI/*", "/onvif/*"]'

echo "  Added: iot_device_probing"

# ============================================================================
# Category: shell_backdoor
# Blocks shell and backdoor access attempts
# Performance: Medium (multiple patterns)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:shell_backdoor \
  name "Shell/Backdoor Detection" \
  description "Blocks attempts to access shells, command execution, and known backdoors" \
  performance "medium" \
  path_patterns '["/shell", "/shell.php", "/cmd", "/cmd.php", "/exec", "/c99.php", "/r57.php", "/webshell*", "/systembc", "/alfa*", "/wso*", "/b374k*", "/c100*", "*.php?cmd=*", "*.php?exec=*", "*.asp?cmd=*", "/cgi-bin/php*", "/cgi-bin/*.sh", "/cgi-bin/*.pl"]'

echo "  Added: shell_backdoor"

# ============================================================================
# Category: protocol_anomalies
# Blocks protocol-level anomalies
# Performance: High (header inspection)
# ============================================================================
$REDIS_CMD HSET fh:bot_signatures:protocol_anomalies \
  name "Protocol Anomalies" \
  description "Blocks malformed requests and unusual HTTP methods. May affect older browsers." \
  performance "high" \
  header_rules '["!Host", "!Accept"]' \
  methods '["PROPFIND", "OPTIONS", "TRACE", "CONNECT", "DEBUG"]'

echo "  Added: protocol_anomalies"

echo ""
echo "Bot protection signatures initialized successfully!"
echo ""
echo "Available categories:"
$REDIS_CMD KEYS "fh:bot_signatures:*" | sort | while read key; do
  name=$($REDIS_CMD HGET "$key" name)
  performance=$($REDIS_CMD HGET "$key" performance)
  echo "  - ${key#fh:bot_signatures:}: $name (${performance:-low} impact)"
done
