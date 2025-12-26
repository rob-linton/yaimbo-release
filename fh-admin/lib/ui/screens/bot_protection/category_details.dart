// Static category detail information for bot protection expander sections.
//
// This content is stored in the frontend rather than Redis because:
// - Educational content doesn't need to be dynamically configurable
// - Keeps Redis schema focused on detection patterns
// - Allows rich formatting without JSON complexity

/// Detailed information about a bot protection category for display
/// in the expandable section of each category card.
class CategoryDetailInfo {
  final String detailedDescription;
  final String risks;
  final List<String> vulnerableApps;
  final List<String> exampleAttacks;

  const CategoryDetailInfo({
    required this.detailedDescription,
    required this.risks,
    required this.vulnerableApps,
    this.exampleAttacks = const [],
  });
}

const Map<String, CategoryDetailInfo> categoryDetails = {
  'credential_probing': CategoryDetailInfo(
    detailedDescription:
        'Credential probing attacks attempt to access sensitive configuration files that '
        'may contain database passwords, API keys, cloud credentials, and other secrets. '
        'Attackers scan for common file paths like .env, .git/config, wp-config.php, and '
        'various IDE configuration files that developers accidentally expose.',
    risks:
        'If successful, attackers can obtain database credentials, AWS/GCP keys, API tokens, '
        'and other secrets. This often leads to full system compromise, data breaches, or '
        'cryptocurrency mining on compromised cloud accounts.',
    vulnerableApps: [
      'Laravel (.env files)',
      'Django (settings.py, .env)',
      'Node.js (.env, config.json)',
      'WordPress (wp-config.php)',
      'Ruby on Rails (database.yml)',
      'Git repositories (.git/config)',
      'VS Code Remote (sftp.json)',
    ],
    exampleAttacks: ['/.env', '/.git/config', '/wp-config.php.bak'],
  ),
  'security_scanners': CategoryDetailInfo(
    detailedDescription:
        'Security scanners are automated tools used to discover vulnerabilities at scale. '
        'While some are used legitimately for security research, the vast majority of '
        'scanner traffic comes from malicious actors performing reconnaissance before '
        'targeted attacks.',
    risks:
        'Scanners identify vulnerabilities in your infrastructure that can be exploited '
        'in follow-up attacks. They also consume server resources and can trigger false '
        'alarms in security monitoring systems.',
    vulnerableApps: [
      'All web applications',
      'APIs with known CVEs',
      'Outdated CMS installations',
      'Unpatched frameworks',
    ],
    exampleAttacks: ['Nmap scan', 'zgrab probe', 'Nuclei templates'],
  ),
  'headless_browsers': CategoryDetailInfo(
    detailedDescription:
        'Headless browsers are browser engines running without a GUI, commonly used for '
        'web scraping, credential stuffing, and bypassing bot detection. They can execute '
        'JavaScript and appear more legitimate than simple HTTP clients.',
    risks:
        'Headless browsers enable sophisticated attacks including credential stuffing, '
        'content scraping, price manipulation, fake account creation, and bypassing '
        'CAPTCHAs through automation.',
    vulnerableApps: [
      'E-commerce sites (price scraping)',
      'Login pages (credential stuffing)',
      'Ticketing systems (scalper bots)',
      'Social media (fake engagement)',
    ],
  ),
  'bot_frameworks': CategoryDetailInfo(
    detailedDescription:
        'Bot frameworks include common HTTP libraries and tools used for automated requests. '
        'While legitimate for API integrations, they are heavily used for scraping, spam, '
        'and automated attacks. This category has higher false-positive risk.',
    risks:
        'Automated bots can scrape content, submit spam forms, perform DDoS attacks, and '
        'abuse APIs. However, blocking these may affect legitimate API clients and webhooks.',
    vulnerableApps: [
      'Public APIs without authentication',
      'Contact forms',
      'Comment sections',
      'Any unauthenticated endpoint',
    ],
  ),
  'phpunit_rce': CategoryDetailInfo(
    detailedDescription:
        'CVE-2017-9841 is a critical remote code execution vulnerability in PHPUnit. '
        'Attackers can execute arbitrary PHP code by sending requests to exposed '
        'eval-stdin.php files in vendor directories.',
    risks:
        'Complete server compromise. Attackers can execute any code, install backdoors, '
        'steal data, or use the server for further attacks. This is a critical severity '
        'vulnerability.',
    vulnerableApps: [
      'PHPUnit < 4.8.28 or 5.x < 5.6.3',
      'Laravel (if vendor exposed)',
      'Symfony',
      'Any PHP app with exposed vendor/',
    ],
    exampleAttacks: ['/vendor/phpunit/phpunit/src/Util/PHP/eval-stdin.php'],
  ),
  'wordpress_attacks': CategoryDetailInfo(
    detailedDescription:
        'WordPress-specific attacks target the login page, admin area, XML-RPC interface, '
        'and known plugin vulnerabilities. These include brute force login attempts, '
        'user enumeration, and exploitation of outdated plugins.',
    risks:
        'Account takeover, defacement, malware injection, SEO spam, and using the '
        'compromised site as part of botnets. WordPress powers ~40% of the web, making '
        'it a prime target.',
    vulnerableApps: [
      'WordPress (all versions)',
      'WooCommerce',
      'Popular plugins (Contact Form 7, Yoast)',
      'Themes with vulnerabilities',
    ],
    exampleAttacks: ['/wp-login.php', '/xmlrpc.php', '/wp-admin/'],
  ),
  'path_traversal': CategoryDetailInfo(
    detailedDescription:
        'Path traversal attacks use sequences like ../ to escape the web root and access '
        'files elsewhere on the server. Attackers target /etc/passwd, configuration files, '
        'and application source code.',
    risks:
        'Exposure of sensitive system files, configuration data, source code, and '
        'potentially credentials. Can lead to full system compromise when combined '
        'with other vulnerabilities.',
    vulnerableApps: [
      'PHP apps with file operations',
      'Node.js with improper path handling',
      'Java apps (Spring, Struts)',
      'Any app serving user-specified files',
    ],
    exampleAttacks: ['/../../../etc/passwd', '/..%2f..%2f..%2fetc/passwd'],
  ),
  'api_discovery': CategoryDetailInfo(
    detailedDescription:
        'API discovery attacks probe for exposed management endpoints, documentation, '
        'and debugging interfaces. Targets include Spring Actuator, Swagger/OpenAPI docs, '
        'Prometheus metrics, and GraphQL introspection.',
    risks:
        'Exposed actuator endpoints can reveal environment variables, perform heap dumps, '
        'or even allow remote code execution. API documentation reveals attack surface '
        'for further exploitation.',
    vulnerableApps: [
      'Spring Boot (actuator endpoints)',
      'Node.js (express-actuator)',
      'Swagger/OpenAPI exposed',
      'Prometheus/Grafana without auth',
      'GraphQL with introspection',
    ],
    exampleAttacks: ['/actuator/env', '/swagger-ui.html', '/.well-known/'],
  ),
  'admin_probing': CategoryDetailInfo(
    detailedDescription:
        'Admin panel discovery scans for common administrative interfaces, login pages, '
        'and management consoles. Attackers look for phpMyAdmin, cPanel, admin dashboards, '
        'and CMS backends.',
    risks:
        'Finding admin panels allows targeted brute force attacks, exploitation of '
        'authentication vulnerabilities, and access to privileged functionality if '
        'default credentials are used.',
    vulnerableApps: [
      'phpMyAdmin',
      'cPanel/WHM',
      'Webmin',
      'Django Admin',
      'WordPress wp-admin',
      'Custom admin panels',
    ],
    exampleAttacks: ['/admin/', '/phpmyadmin/', '/manager/html'],
  ),
  'iot_device_probing': CategoryDetailInfo(
    detailedDescription:
        'IoT/network device probing targets routers, cameras, NAS devices, and embedded '
        'systems. Attackers look for default credentials, known vulnerabilities, and '
        'unpatched firmware in network equipment.',
    risks:
        'Compromised IoT devices join botnets (like Mirai), enable network pivoting, '
        'or become cryptocurrency miners. These devices often have poor security and '
        'are rarely updated.',
    vulnerableApps: [
      'Ubiquiti/UniFi devices',
      'Hikvision cameras',
      'QNAP/Synology NAS',
      'Consumer routers (Netgear, TP-Link)',
      'DVR/NVR systems',
    ],
    exampleAttacks: ['/sdk/', '/hnap1/', '/cgi-bin/'],
  ),
  'shell_backdoor': CategoryDetailInfo(
    detailedDescription:
        'Shell/backdoor detection identifies attempts to access web shells, command '
        'execution endpoints, and known malware paths. These are often planted after '
        'initial compromise or targeted by opportunistic scanners.',
    risks:
        'Web shells provide persistent remote access, allowing attackers to execute '
        'commands, upload files, pivot to internal networks, and maintain long-term '
        'presence even after the initial vulnerability is patched.',
    vulnerableApps: [
      'Previously compromised servers',
      'PHP apps (c99, r57 shells)',
      'File upload functionality',
      'Servers with weak permissions',
    ],
    exampleAttacks: ['/shell.php', '/c99.php', '/cmd.asp'],
  ),
  'protocol_anomalies': CategoryDetailInfo(
    detailedDescription:
        'Protocol anomaly detection identifies malformed or unusual HTTP requests that '
        'deviate from normal browser behavior. This includes missing required headers, '
        'unusual HTTP methods, and malformed request structures.',
    risks:
        'Protocol anomalies often indicate automated tools, vulnerability scanners, or '
        'exploit attempts. However, this category may affect older browsers or unusual '
        'but legitimate clients.',
    vulnerableApps: [
      'All web applications',
      'APIs expecting browser clients',
      'WebDAV servers (PROPFIND attacks)',
    ],
  ),
};
