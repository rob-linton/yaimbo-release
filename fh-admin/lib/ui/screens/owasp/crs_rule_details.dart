// Static CRS rule detail information for OWASP WAF rules.
//
// This content is stored in the frontend rather than Redis because:
// - Educational content doesn't need to be dynamically configurable
// - Keeps Redis schema focused on rule patterns
// - Allows rich formatting without JSON complexity
//
// Only commonly triggered rules are documented here.
// Rules without entries will fall back to displaying the msg field from Redis.

/// Detailed information about a CRS rule for display in the rule detail dialog.
class CrsRuleDetailInfo {
  final String title;
  final String description;
  final String importance;
  final List<String> commonFalsePositives;

  const CrsRuleDetailInfo({
    required this.title,
    required this.description,
    required this.importance,
    this.commonFalsePositives = const [],
  });
}

/// Static details for commonly triggered CRS rules.
///
/// Keys are rule IDs (e.g., "942100").
/// Rules not in this map will show their msg field from Redis.
const Map<String, CrsRuleDetailInfo> crsRuleDetails = {
  // ============================================
  // SQL Injection Rules (942xxx)
  // ============================================
  '942100': CrsRuleDetailInfo(
    title: 'SQL Injection via libinjection',
    description:
        'Uses the libinjection library to detect SQL injection fingerprints. '
        'This is the primary SQLi detection rule using lexical analysis to identify '
        'attack patterns regardless of encoding or obfuscation.',
    importance:
        'Critical - SQL injection can lead to full database compromise, data theft, '
        'authentication bypass, and complete system takeover.',
    commonFalsePositives: [
      'GraphQL queries with complex field selections',
      'REST APIs accepting SQL-like filter syntax (e.g., OData)',
      'CMS platforms with WYSIWYG editors',
      'Applications using Base64-encoded data',
      'Search queries containing SQL keywords',
    ],
  ),
  '942110': CrsRuleDetailInfo(
    title: 'SQL Injection Attack: Common Injection Testing Detected',
    description:
        'Detects common SQL injection testing patterns like OR 1=1, OR "a"="a", '
        'and similar tautologies used to bypass authentication or extract data.',
    importance:
        'High - These patterns are commonly used in authentication bypass attacks '
        'and automated SQL injection scanning tools.',
    commonFalsePositives: [
      'Mathematical expressions in URLs',
      'Boolean filters in API queries',
      'Comparison operators in search parameters',
    ],
  ),
  '942120': CrsRuleDetailInfo(
    title: 'SQL Injection Attack: SQL Operator Detected',
    description:
        'Detects SQL operators like UNION, SELECT, INSERT, UPDATE, DELETE in request '
        'parameters that may indicate an injection attempt.',
    importance:
        'High - SQL operators in user input typically indicate injection attempts '
        'designed to manipulate database queries.',
    commonFalsePositives: [
      'E-commerce union/membership features',
      'Analytics dashboards with custom queries',
      'Search functionality with advanced operators',
      'User-submitted content mentioning databases',
    ],
  ),
  '942130': CrsRuleDetailInfo(
    title: 'SQL Injection Attack: SQL Tautology Detected',
    description:
        'Detects SQL tautologies (always-true conditions) commonly used to bypass '
        'WHERE clauses in SQL injection attacks.',
    importance:
        'High - Tautologies like 1=1 or "a"="a" are classic authentication bypass techniques.',
    commonFalsePositives: [
      'Legitimate comparison expressions',
      'Debug or diagnostic parameters',
      'Form validation expressions',
    ],
  ),
  '942140': CrsRuleDetailInfo(
    title: 'SQL Injection Attack: Common DB Names Detected',
    description:
        'Detects references to common database system tables and schema names like '
        'information_schema, mysql, sys, master that attackers probe for metadata.',
    importance:
        'High - Accessing schema information helps attackers map your database structure.',
    commonFalsePositives: [
      'Database admin panels',
      'Documentation or help pages',
      'Educational content about databases',
    ],
  ),
  '942150': CrsRuleDetailInfo(
    title: 'SQL Injection Attack',
    description:
        'Generic SQL injection detection rule that matches common injection patterns '
        'not covered by more specific rules.',
    importance:
        'Medium - Provides broad coverage for SQL injection patterns.',
    commonFalsePositives: [
      'Complex form submissions',
      'Technical content with SQL examples',
    ],
  ),
  '942160': CrsRuleDetailInfo(
    title: 'Detects blind SQLi tests using sleep() or benchmark()',
    description:
        'Detects time-based blind SQL injection attempts using sleep(), benchmark(), '
        'waitfor delay, or pg_sleep functions to infer database responses.',
    importance:
        'Critical - Blind SQLi can extract data even without visible error messages.',
    commonFalsePositives: [
      'Legitimate API calls with "sleep" in names',
      'Benchmark testing tools',
    ],
  ),
  '942170': CrsRuleDetailInfo(
    title: 'Detects SQL benchmark and sleep injection attempts',
    description:
        'Extended detection for time-based SQL injection including database-specific '
        'delay functions and benchmark patterns.',
    importance:
        'High - Time-based attacks are difficult to detect through traditional logging.',
    commonFalsePositives: [
      'Performance testing applications',
      'Monitoring tools with benchmark endpoints',
    ],
  ),
  '942180': CrsRuleDetailInfo(
    title: 'Detects basic SQL authentication bypass attempts',
    description:
        'Detects classic authentication bypass patterns using comment sequences '
        'like ---, /* */, or # to terminate SQL statements.',
    importance:
        'Critical - Authentication bypass is one of the most dangerous SQL injection outcomes.',
    commonFalsePositives: [
      'URLs containing comment-like syntax',
      'Markdown content with code blocks',
      'Programming content with comments',
    ],
  ),
  '942190': CrsRuleDetailInfo(
    title: 'Detects MSSQL code execution and information gathering attempts',
    description:
        'Detects Microsoft SQL Server specific attack patterns including xp_cmdshell, '
        'sp_executesql, and other dangerous stored procedures.',
    importance:
        'Critical - MSSQL specific attacks can lead to operating system command execution.',
    commonFalsePositives: [
      'MSSQL admin tools',
      'Database migration scripts',
    ],
  ),
  '942200': CrsRuleDetailInfo(
    title: 'Detects MySQL comment-/space-obfuscated injections',
    description:
        'Detects MySQL-specific obfuscation techniques using inline comments and '
        'unusual whitespace to evade detection.',
    importance:
        'High - Obfuscation is commonly used to bypass simpler WAF rules.',
    commonFalsePositives: [
      'Legitimate MySQL admin interfaces',
      'Database documentation pages',
    ],
  ),
  '942210': CrsRuleDetailInfo(
    title: 'Detects chained SQL injection attempts',
    description:
        'Detects multiple SQL injection payloads chained together, indicating '
        'sophisticated or automated attack attempts.',
    importance:
        'High - Chained attacks attempt to maximize exploitation success.',
    commonFalsePositives: [
      'Complex API requests with multiple parameters',
    ],
  ),
  '942230': CrsRuleDetailInfo(
    title: 'Detects conditional SQL injection attempts',
    description:
        'Detects conditional SQL injection using CASE WHEN, IF(), or similar '
        'constructs to exfiltrate data conditionally.',
    importance:
        'High - Conditional SQLi can extract data bit by bit through inference.',
    commonFalsePositives: [
      'Applications with conditional logic in URLs',
      'A/B testing parameters',
    ],
  ),
  '942260': CrsRuleDetailInfo(
    title: 'Detects basic SQL authentication bypass attempts 2/3',
    description:
        'Additional authentication bypass detection covering less common '
        'but still effective bypass techniques.',
    importance:
        'High - Covers edge cases in authentication bypass detection.',
    commonFalsePositives: [
      'Similar to 942180',
    ],
  ),
  '942270': CrsRuleDetailInfo(
    title: 'Looking for basic sql injection',
    description:
        'Broad pattern matching for basic SQL injection attempts including '
        'common keywords and syntax patterns.',
    importance:
        'Medium - Baseline detection for common injection patterns.',
    commonFalsePositives: [
      'Natural language containing SQL keywords',
      'Technical documentation',
    ],
  ),
  '942280': CrsRuleDetailInfo(
    title: 'Detects Postgres pg_sleep injection, waitfor delay attacks',
    description:
        'PostgreSQL-specific time-based blind injection detection.',
    importance:
        'High - PostgreSQL is widely used and time-based attacks are effective.',
    commonFalsePositives: [
      'PostgreSQL admin tools',
    ],
  ),
  '942290': CrsRuleDetailInfo(
    title: 'Finds basic MongoDB SQL injection attempts',
    description:
        r'Detects MongoDB-specific NoSQL injection patterns including $where, '
        r'$gt, $ne, and other MongoDB operators.',
    importance:
        'High - NoSQL injection can bypass authentication and extract data.',
    commonFalsePositives: [
      'MongoDB admin interfaces',
      'APIs using MongoDB-style query syntax',
    ],
  ),
  '942300': CrsRuleDetailInfo(
    title: 'Detects MySQL comments, conditions and ch(a)r injections',
    description:
        'Detects MySQL-specific injection patterns using CHAR() function, '
        'comments, and conditional expressions.',
    importance:
        'Medium - These techniques are used to bypass string-based detection.',
    commonFalsePositives: [
      'Character encoding applications',
    ],
  ),
  '942310': CrsRuleDetailInfo(
    title: 'Detects chained SQL injection attempts 2/2',
    description:
        'Additional detection for complex chained SQL injection patterns.',
    importance:
        'Medium - Complements 942210 for comprehensive coverage.',
    commonFalsePositives: [
      'Complex nested API parameters',
    ],
  ),
  '942320': CrsRuleDetailInfo(
    title: 'Detects MySQL and PostgreSQL stored procedure/function injections',
    description:
        'Detects attempts to call or create stored procedures and functions '
        'in MySQL and PostgreSQL databases.',
    importance:
        'High - Stored procedure abuse can lead to privilege escalation.',
    commonFalsePositives: [
      'Database admin panels',
      'ORM debugging output',
    ],
  ),
  '942330': CrsRuleDetailInfo(
    title: 'Detects classic SQL injection probings 1/3',
    description:
        'Classic SQL injection patterns commonly used in initial probing phases.',
    importance:
        'Medium - Probing attempts indicate reconnaissance activity.',
    commonFalsePositives: [
      'Error messages containing SQL terms',
    ],
  ),
  '942340': CrsRuleDetailInfo(
    title: 'Detects basic SQL authentication bypass attempts 3/3',
    description:
        'Final set of authentication bypass detection patterns.',
    importance:
        'Medium - Completes coverage of auth bypass techniques.',
    commonFalsePositives: [
      'Similar to 942180 and 942260',
    ],
  ),
  '942350': CrsRuleDetailInfo(
    title: 'Detects MySQL UDF injection and other data/structure manipulation attempts',
    description:
        'Detects User Defined Function injection and data manipulation attacks.',
    importance:
        'Critical - UDF injection can lead to system command execution.',
    commonFalsePositives: [
      'Database management applications',
    ],
  ),
  '942360': CrsRuleDetailInfo(
    title: 'Detects concatenated basic SQL injection and SQLLFI attempts',
    description:
        'Detects SQL injection combined with Local File Inclusion attempts.',
    importance:
        'Critical - Combined attacks are particularly dangerous.',
    commonFalsePositives: [
      'Complex file path parameters',
    ],
  ),
  '942370': CrsRuleDetailInfo(
    title: 'Detects classic SQL injection probings 2/3',
    description:
        'Continuation of classic SQL injection probing detection.',
    importance:
        'Medium - Part of comprehensive probing detection.',
    commonFalsePositives: [
      'Technical documentation with SQL examples',
    ],
  ),
  '942380': CrsRuleDetailInfo(
    title: 'SQL Injection Attack',
    description:
        'Generic SQL injection detection for patterns not covered elsewhere.',
    importance:
        'Medium - Catch-all for various injection techniques.',
    commonFalsePositives: [
      'Various depending on matched pattern',
    ],
  ),
  '942390': CrsRuleDetailInfo(
    title: 'SQL Injection Attack',
    description:
        'Additional SQL injection pattern detection.',
    importance:
        'Medium - Extends coverage for edge cases.',
    commonFalsePositives: [
      'Complex query parameters',
    ],
  ),
  '942400': CrsRuleDetailInfo(
    title: 'SQL Injection Attack',
    description:
        'Broad SQL injection detection for common attack patterns.',
    importance:
        'Medium - General purpose SQLi detection.',
    commonFalsePositives: [
      'Applications with SQL-like syntax in parameters',
    ],
  ),

  // ============================================
  // Cross-Site Scripting Rules (941xxx)
  // ============================================
  '941100': CrsRuleDetailInfo(
    title: 'XSS Attack Detected via libinjection',
    description:
        'Uses the libinjection library to detect XSS fingerprints through '
        'lexical analysis of input data.',
    importance:
        'Critical - XSS attacks can steal session cookies, credentials, and '
        'perform actions on behalf of users.',
    commonFalsePositives: [
      'Rich text editors (TinyMCE, CKEditor, Quill)',
      'Code snippet sharing platforms',
      'HTML email template builders',
      'Web-based IDEs and code playgrounds',
    ],
  ),
  '941110': CrsRuleDetailInfo(
    title: 'XSS Filter - Category 1: Script Tag Vector',
    description:
        'Detects <script> tags in request parameters, a primary XSS vector.',
    importance:
        'Critical - Script tag injection is the most common XSS attack type.',
    commonFalsePositives: [
      'WYSIWYG editors',
      'Code documentation',
      'HTML template submissions',
    ],
  ),
  '941120': CrsRuleDetailInfo(
    title: 'XSS Filter - Category 2: Event Handler Vector',
    description:
        'Detects event handler attributes like onerror, onload, onclick '
        'that can execute JavaScript.',
    importance:
        'High - Event handlers are common XSS vectors that bypass script tag filters.',
    commonFalsePositives: [
      'Legitimate HTML with event handlers',
      'Widget/embed code submissions',
    ],
  ),
  '941130': CrsRuleDetailInfo(
    title: 'XSS Filter - Category 3: Attribute Vector',
    description:
        'Detects XSS via HTML attributes that can execute code, including '
        'javascript: and data: URIs.',
    importance:
        'High - Attribute-based XSS bypasses traditional script tag detection.',
    commonFalsePositives: [
      'Legitimate javascript: or data: URLs',
      'Inline image data URIs',
    ],
  ),
  '941140': CrsRuleDetailInfo(
    title: 'XSS Filter - Category 4: JavaScript URI Vector',
    description:
        'Specifically targets javascript: URI protocol handlers.',
    importance:
        'High - JavaScript URIs can execute code when clicked or loaded.',
    commonFalsePositives: [
      'Bookmarklet code',
      'Legacy JavaScript navigation',
    ],
  ),
  '941150': CrsRuleDetailInfo(
    title: 'XSS Filter - Category 5: Disallowed HTML Attributes',
    description:
        'Detects dangerous HTML attributes beyond event handlers.',
    importance:
        'Medium - Certain attributes can be abused for XSS in specific contexts.',
    commonFalsePositives: [
      'Complex HTML forms',
      'Custom data attributes',
    ],
  ),
  '941160': CrsRuleDetailInfo(
    title: 'NoScript XSS InjectionChecker: HTML Injection',
    description:
        'Ported from NoScript browser extension, detects HTML injection patterns.',
    importance:
        'High - Comprehensive HTML injection detection from battle-tested source.',
    commonFalsePositives: [
      'Rich text content',
      'Markdown with HTML',
    ],
  ),
  '941170': CrsRuleDetailInfo(
    title: 'NoScript XSS InjectionChecker: Attribute Injection',
    description:
        'Detects attribute-based injection attempts from NoScript patterns.',
    importance:
        'High - Covers advanced attribute injection techniques.',
    commonFalsePositives: [
      'Forms with complex attribute values',
    ],
  ),
  '941180': CrsRuleDetailInfo(
    title: 'Node-Validator Blacklist Keywords',
    description:
        'Blocks keywords commonly associated with XSS attacks.',
    importance:
        'Medium - Keyword-based detection for common attack strings.',
    commonFalsePositives: [
      'Technical discussions',
      'Security-related content',
    ],
  ),
  '941190': CrsRuleDetailInfo(
    title: 'XSS Using style sheets',
    description:
        'Detects XSS via CSS style attributes and expressions.',
    importance:
        'Medium - CSS-based XSS works in some older browsers.',
    commonFalsePositives: [
      'Inline styling',
      'CSS-in-JS content',
    ],
  ),
  '941200': CrsRuleDetailInfo(
    title: 'XSS using VML frames',
    description:
        'Detects VML (Vector Markup Language) based XSS attacks.',
    importance:
        'Low - VML is largely deprecated but still affects some environments.',
    commonFalsePositives: [
      'Legacy Microsoft document formats',
    ],
  ),
  '941210': CrsRuleDetailInfo(
    title: 'XSS using obfuscated JavaScript',
    description:
        'Detects obfuscated JavaScript designed to evade detection.',
    importance:
        'High - Obfuscation is commonly used to bypass WAF rules.',
    commonFalsePositives: [
      'Minified JavaScript libraries',
      'Encoded content',
    ],
  ),
  '941220': CrsRuleDetailInfo(
    title: 'XSS using obfuscated VBScript',
    description:
        'Detects obfuscated VBScript XSS (Internet Explorer specific).',
    importance:
        'Low - VBScript XSS only affects older IE versions.',
    commonFalsePositives: [
      'Legacy Microsoft content',
    ],
  ),
  '941230': CrsRuleDetailInfo(
    title: 'XSS using embed tag',
    description:
        'Detects XSS via <embed> tags that can load malicious content.',
    importance:
        'Medium - Embed tags can load Flash or other active content.',
    commonFalsePositives: [
      'Legitimate embedded content',
      'Video embeds',
    ],
  ),
  '941240': CrsRuleDetailInfo(
    title: 'XSS using import or implementation attribute',
    description:
        'Detects XSS via import statements and implementation attributes.',
    importance:
        'Medium - These attributes can load external malicious scripts.',
    commonFalsePositives: [
      'Module import syntax',
      'Web component code',
    ],
  ),
  '941250': CrsRuleDetailInfo(
    title: 'IE XSS Filters - Attack Detected',
    description:
        'Detection patterns from Internet Explorer XSS filters.',
    importance:
        'Medium - Covers IE-specific XSS vectors.',
    commonFalsePositives: [
      'Complex nested HTML',
    ],
  ),
  '941260': CrsRuleDetailInfo(
    title: 'XSS using meta tag',
    description:
        'Detects XSS via <meta> refresh and other meta tag abuse.',
    importance:
        'Medium - Meta refresh can redirect to malicious pages.',
    commonFalsePositives: [
      'Legitimate meta tag submissions',
    ],
  ),
  '941270': CrsRuleDetailInfo(
    title: 'XSS using link href',
    description:
        'Detects XSS via <link> tags with malicious href values.',
    importance:
        'Medium - Link tags can load malicious stylesheets or resources.',
    commonFalsePositives: [
      'CSS link submissions',
    ],
  ),
  '941280': CrsRuleDetailInfo(
    title: 'XSS using base tag',
    description:
        'Detects XSS via <base> tags that can redirect relative URLs.',
    importance:
        'High - Base tag hijacking can redirect all relative URLs to attacker.',
    commonFalsePositives: [
      'Legitimate base tag usage',
    ],
  ),
  '941290': CrsRuleDetailInfo(
    title: 'XSS using applet tag',
    description:
        'Detects XSS via <applet> tags (Java applets).',
    importance:
        'Low - Java applets are deprecated in modern browsers.',
    commonFalsePositives: [
      'Legacy Java content',
    ],
  ),
  '941300': CrsRuleDetailInfo(
    title: 'XSS using object tag',
    description:
        'Detects XSS via <object> tags that can embed active content.',
    importance:
        'Medium - Object tags can embed Flash, ActiveX, or other plugins.',
    commonFalsePositives: [
      'Embedded multimedia',
      'Legacy plugin content',
    ],
  ),
  '941310': CrsRuleDetailInfo(
    title: 'US-ASCII Malformed Encoding XSS Filter',
    description:
        'Detects XSS using malformed US-ASCII character encoding.',
    importance:
        'Medium - Encoding attacks bypass UTF-8 based detection.',
    commonFalsePositives: [
      'Non-standard character encodings',
    ],
  ),
  '941320': CrsRuleDetailInfo(
    title: 'Possible XSS Attack Detected - HTML Tag Handler',
    description:
        'Generic HTML tag handler for XSS detection.',
    importance:
        'Medium - Catch-all for various HTML-based XSS.',
    commonFalsePositives: [
      'Rich HTML content',
    ],
  ),
  '941330': CrsRuleDetailInfo(
    title: 'IE XSS Filters - Attack Detected',
    description:
        'Additional IE-specific XSS detection patterns.',
    importance:
        'Medium - Legacy IE attack vector coverage.',
    commonFalsePositives: [
      'Complex JavaScript expressions',
    ],
  ),
  '941340': CrsRuleDetailInfo(
    title: 'IE XSS Filters - Attack Detected',
    description:
        'Extended IE XSS filter patterns.',
    importance:
        'Medium - Comprehensive IE coverage.',
    commonFalsePositives: [
      'Encoded JavaScript',
    ],
  ),
  '941350': CrsRuleDetailInfo(
    title: 'UTF-7 Encoding IE XSS',
    description:
        'Detects UTF-7 encoding used to bypass XSS filters in IE.',
    importance:
        'Low - UTF-7 XSS only affects very old IE versions.',
    commonFalsePositives: [
      'UTF-7 encoded content',
    ],
  ),

  // ============================================
  // Remote Code Execution Rules (932xxx)
  // ============================================
  '932100': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Unix Command Injection',
    description:
        'Detects Unix/Linux shell command injection attempts using command '
        'chaining, piping, and command substitution.',
    importance:
        'Critical - Command injection leads to complete server compromise.',
    commonFalsePositives: [
      'Terminal/shell applications',
      'DevOps tools and dashboards',
      'Log viewers showing command output',
    ],
  ),
  '932105': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Unix Command Injection',
    description:
        'Extended Unix command injection detection patterns.',
    importance:
        'Critical - Comprehensive RCE coverage for Unix systems.',
    commonFalsePositives: [
      'Shell command documentation',
      'Script examples in content',
    ],
  ),
  '932110': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Windows Command Injection',
    description:
        'Detects Windows command injection via cmd.exe and PowerShell patterns.',
    importance:
        'Critical - Windows RCE can lead to domain compromise.',
    commonFalsePositives: [
      'Windows admin tools',
      'PowerShell documentation',
    ],
  ),
  '932115': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Windows Command Injection',
    description:
        'Extended Windows command injection patterns.',
    importance:
        'Critical - Additional Windows RCE coverage.',
    commonFalsePositives: [
      'Windows command references',
    ],
  ),
  '932120': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Windows PowerShell Command Found',
    description:
        'Detects PowerShell-specific command patterns and cmdlets.',
    importance:
        'Critical - PowerShell is a powerful attack vector on Windows.',
    commonFalsePositives: [
      'PowerShell scripts',
      'Windows automation tools',
    ],
  ),
  '932130': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Unix Shell Expression Found',
    description:
        r'Detects shell expressions like $(), backticks, and variable expansion.',
    importance:
        'High - Shell expressions can execute arbitrary commands.',
    commonFalsePositives: [
      'Bash scripts',
      'Shell documentation',
    ],
  ),
  '932140': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Windows FOR/IF Command Found',
    description:
        'Detects Windows batch FOR and IF command abuse.',
    importance:
        'Medium - Batch commands can be used for reconnaissance.',
    commonFalsePositives: [
      'Batch script content',
    ],
  ),
  '932150': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Direct Unix Command Execution',
    description:
        'Detects direct execution of common Unix commands in input.',
    importance:
        'High - Direct command patterns indicate active exploitation.',
    commonFalsePositives: [
      'Unix command tutorials',
      'Sysadmin content',
    ],
  ),
  '932160': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Unix Shell Code Found',
    description:
        'Detects shell code patterns used in exploitation.',
    importance:
        'Critical - Shell code indicates advanced exploitation attempts.',
    commonFalsePositives: [
      'Security research content',
    ],
  ),
  '932170': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Shellshock (CVE-2014-6271)',
    description:
        'Detects Shellshock vulnerability exploitation attempts.',
    importance:
        'Critical - Shellshock affected millions of servers worldwide.',
    commonFalsePositives: [
      'Function definitions in environment',
    ],
  ),
  '932171': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Shellshock (CVE-2014-6271)',
    description:
        'Additional Shellshock pattern detection.',
    importance:
        'Critical - Comprehensive Shellshock coverage.',
    commonFalsePositives: [
      'Similar to 932170',
    ],
  ),
  '932180': CrsRuleDetailInfo(
    title: 'Restricted File Upload Attempt',
    description:
        'Detects attempts to upload dangerous file types.',
    importance:
        'High - Malicious uploads can lead to RCE.',
    commonFalsePositives: [
      'Legitimate script uploads',
      'Developer file sharing',
    ],
  ),

  // ============================================
  // Local File Inclusion Rules (930xxx)
  // ============================================
  '930100': CrsRuleDetailInfo(
    title: 'Path Traversal Attack (/../)',
    description:
        'Detects path traversal sequences like ../ or ..%2f to access files '
        'outside the web root.',
    importance:
        'High - Path traversal can expose configuration files, source code, and secrets.',
    commonFalsePositives: [
      'Relative URL navigation',
      'File browser applications',
      'Version control paths',
    ],
  ),
  '930110': CrsRuleDetailInfo(
    title: 'Path Traversal Attack (/../)',
    description:
        'Extended path traversal detection with URL encoding variations.',
    importance:
        'High - Encoded traversal bypasses simple detection.',
    commonFalsePositives: [
      'Encoded relative paths',
    ],
  ),
  '930120': CrsRuleDetailInfo(
    title: 'OS File Access Attempt',
    description:
        'Detects attempts to access operating system files like /etc/passwd, '
        'boot.ini, or win.ini.',
    importance:
        'Critical - OS file access indicates reconnaissance or exploitation.',
    commonFalsePositives: [
      'System administration tools',
      'Documentation mentioning paths',
    ],
  ),
  '930130': CrsRuleDetailInfo(
    title: 'Restricted File Access Attempt',
    description:
        'Detects access attempts to known sensitive files like .htaccess, '
        'web.config, or application configuration files.',
    importance:
        'High - Configuration files contain secrets and security settings.',
    commonFalsePositives: [
      'Web server admin panels',
      'Developer tools',
    ],
  ),

  // ============================================
  // Protocol Enforcement Rules (920xxx)
  // ============================================
  '920100': CrsRuleDetailInfo(
    title: 'Invalid HTTP Request Line',
    description:
        'Detects malformed HTTP request lines that may indicate protocol-level attacks.',
    importance:
        'Medium - Invalid requests often come from attack tools or misconfigured clients.',
    commonFalsePositives: [
      'Legacy HTTP clients',
      'Custom protocol implementations',
    ],
  ),
  '920160': CrsRuleDetailInfo(
    title: 'Content-Length HTTP Header is Not Numeric',
    description:
        'Validates that Content-Length header contains only numeric characters.',
    importance:
        'Medium - Non-numeric Content-Length can cause request smuggling.',
    commonFalsePositives: [
      'Misconfigured proxies',
    ],
  ),
  '920170': CrsRuleDetailInfo(
    title: 'GET or HEAD Request with Body Content',
    description:
        'Detects GET or HEAD requests that include a request body.',
    importance:
        'Low - Unusual but some frameworks accept body in GET requests.',
    commonFalsePositives: [
      'Elasticsearch queries',
      'GraphQL over GET',
      'Some REST frameworks',
    ],
  ),
  '920180': CrsRuleDetailInfo(
    title: 'POST Request Missing Content-Type Header',
    description:
        'Validates that POST requests include Content-Type header.',
    importance:
        'Low - Missing Content-Type can cause parsing issues.',
    commonFalsePositives: [
      'Simple API clients',
      'Webhook integrations',
    ],
  ),
  '920200': CrsRuleDetailInfo(
    title: 'Range: Invalid Last Byte Value',
    description:
        'Validates Range header for denial of service prevention.',
    importance:
        'Medium - Invalid Range headers can cause DoS via Apache Killer.',
    commonFalsePositives: [
      'Media streaming clients',
    ],
  ),
  '920210': CrsRuleDetailInfo(
    title: 'Multiple/Conflicting Connection Headers',
    description:
        'Detects multiple or conflicting Connection headers.',
    importance:
        'Medium - Conflicting headers can cause request smuggling.',
    commonFalsePositives: [
      'Misconfigured load balancers',
    ],
  ),
  '920220': CrsRuleDetailInfo(
    title: 'URL Encoding Abuse Attack Attempt',
    description:
        'Detects double URL encoding or malformed encoding attempts.',
    importance:
        'Medium - Encoding abuse can bypass input validation.',
    commonFalsePositives: [
      'Legitimate double-encoded URLs',
      'API gateways that re-encode',
    ],
  ),
  '920230': CrsRuleDetailInfo(
    title: 'Multiple URL Encoding Detected',
    description:
        'Detects multiple levels of URL encoding.',
    importance:
        'Medium - Multiple encoding layers often indicate evasion attempts.',
    commonFalsePositives: [
      'Nested URL parameters',
    ],
  ),
  '920240': CrsRuleDetailInfo(
    title: 'URL Encoding Abuse Attack Attempt',
    description:
        'Extended URL encoding abuse detection.',
    importance:
        'Medium - Covers additional encoding attack patterns.',
    commonFalsePositives: [
      'Complex encoded content',
    ],
  ),
  '920250': CrsRuleDetailInfo(
    title: 'UTF8 Encoding Abuse Attack Attempt',
    description:
        'Detects malformed or overlong UTF-8 sequences.',
    importance:
        'Medium - UTF-8 abuse can bypass input filters.',
    commonFalsePositives: [
      'Legitimate non-UTF8 content',
      'Binary file uploads',
    ],
  ),
  '920260': CrsRuleDetailInfo(
    title: 'Unicode Full/Half Width Abuse Attack Attempt',
    description:
        'Detects Unicode width manipulation used to evade detection.',
    importance:
        'Low - Full/half width characters can bypass simple patterns.',
    commonFalsePositives: [
      'Japanese/Chinese character input',
    ],
  ),
  '920270': CrsRuleDetailInfo(
    title: 'Invalid Character in Request',
    description:
        'Detects null bytes and other invalid characters in requests.',
    importance:
        'High - Null bytes can truncate strings and cause vulnerabilities.',
    commonFalsePositives: [
      'Binary file uploads',
    ],
  ),
  '920280': CrsRuleDetailInfo(
    title: 'Request Missing a Host Header',
    description:
        'Validates presence of Host header (required in HTTP/1.1).',
    importance:
        'Low - Missing Host header is a protocol violation.',
    commonFalsePositives: [
      'HTTP/1.0 clients',
    ],
  ),
  '920290': CrsRuleDetailInfo(
    title: 'Empty Host Header',
    description:
        'Validates that Host header is not empty.',
    importance:
        'Low - Empty Host header is a protocol violation.',
    commonFalsePositives: [
      'Very old clients',
    ],
  ),
  '920300': CrsRuleDetailInfo(
    title: 'Request Missing an Accept Header',
    description:
        'Validates presence of Accept header.',
    importance:
        'Low - Most legitimate browsers include Accept header.',
    commonFalsePositives: [
      'API clients',
      'Automated tools',
      'Health checks',
    ],
  ),
  '920310': CrsRuleDetailInfo(
    title: 'Request Has an Empty Accept Header',
    description:
        'Validates that Accept header is not empty if present.',
    importance:
        'Very Low - Empty Accept is unusual but not malicious.',
    commonFalsePositives: [
      'Simple HTTP clients',
    ],
  ),
  '920320': CrsRuleDetailInfo(
    title: 'Missing User Agent Header',
    description:
        'Detects requests without User-Agent header.',
    importance:
        'Low - Most legitimate clients include User-Agent.',
    commonFalsePositives: [
      'API calls',
      'Automated integrations',
      'Internal services',
      'Prometheus/monitoring',
    ],
  ),
  '920330': CrsRuleDetailInfo(
    title: 'Empty User Agent Header',
    description:
        'Detects requests with empty User-Agent header.',
    importance:
        'Low - Empty User-Agent is suspicious but common in APIs.',
    commonFalsePositives: [
      'Minimal HTTP clients',
    ],
  ),
  '920340': CrsRuleDetailInfo(
    title: 'Request Containing Content but Missing Content-Type Header',
    description:
        'Validates Content-Type for requests with body.',
    importance:
        'Low - Missing Content-Type can cause parsing issues.',
    commonFalsePositives: [
      'Simple POST clients',
    ],
  ),
  '920350': CrsRuleDetailInfo(
    title: 'Host Header is a Numeric IP Address',
    description:
        'Detects requests using IP address instead of hostname.',
    importance:
        'Very Low - Legitimate for direct IP access.',
    commonFalsePositives: [
      'Internal services',
      'Health checks',
      'Development environments',
    ],
  ),
  '920420': CrsRuleDetailInfo(
    title: 'Request Content Type is not allowed by policy',
    description:
        'Enforces allowed Content-Type values.',
    importance:
        'Low - Content-Type restrictions are policy-based.',
    commonFalsePositives: [
      'Legitimate uncommon content types',
    ],
  ),
  '920430': CrsRuleDetailInfo(
    title: 'HTTP Protocol Version is not allowed by policy',
    description:
        'Enforces allowed HTTP protocol versions.',
    importance:
        'Low - Version restrictions are policy-based.',
    commonFalsePositives: [
      'HTTP/0.9 or HTTP/2 without proper config',
    ],
  ),
  '920440': CrsRuleDetailInfo(
    title: 'URL File Extension is Restricted by Policy',
    description:
        'Blocks access to certain file extensions.',
    importance:
        'Medium - Restricts access to potentially dangerous files.',
    commonFalsePositives: [
      'Legitimate file downloads',
      'Static file access',
    ],
  ),
  '920450': CrsRuleDetailInfo(
    title: 'HTTP Header is Restricted by Policy',
    description:
        'Blocks certain HTTP headers.',
    importance:
        'Low - Header restrictions are policy-based.',
    commonFalsePositives: [
      'Legitimate proxy headers',
    ],
  ),
  '920460': CrsRuleDetailInfo(
    title: 'Abnormal Character Escapes in Request',
    description:
        'Detects unusual escape sequences in requests.',
    importance:
        'Low - Unusual escapes may indicate evasion attempts.',
    commonFalsePositives: [
      'Legitimate encoded content',
    ],
  ),
  '920470': CrsRuleDetailInfo(
    title: 'Illegal Content-Type Header',
    description:
        'Validates Content-Type header format.',
    importance:
        'Low - Malformed Content-Type is usually a misconfiguration.',
    commonFalsePositives: [
      'Misconfigured clients',
    ],
  ),
  '920480': CrsRuleDetailInfo(
    title: 'Request Content Type Charset is not Allowed by Policy',
    description:
        'Enforces allowed character sets in Content-Type.',
    importance:
        'Low - Charset restrictions are policy-based.',
    commonFalsePositives: [
      'Legitimate non-standard charsets',
    ],
  ),

  // ============================================
  // Remote File Inclusion Rules (931xxx)
  // ============================================
  '931100': CrsRuleDetailInfo(
    title: 'Possible RFI Attack: URL Parameter using IP Address',
    description:
        'Detects Remote File Inclusion attempts using IP addresses in URL '
        'parameters with protocols like file://, http://, https://.',
    importance:
        'Critical - RFI can lead to remote code execution by including '
        'malicious files from attacker-controlled servers.',
    commonFalsePositives: [
      'OAuth/OIDC callbacks with external redirect URIs',
      'Webhook integrations with external URLs',
      'API calls that reference external resources',
    ],
  ),
  '931110': CrsRuleDetailInfo(
    title: 'Possible RFI Attack: Common Vulnerable Parameter Name with URL',
    description:
        'Detects RFI attacks targeting commonly vulnerable parameter names like '
        '"include", "path", "file" containing URL protocols.',
    importance:
        'Critical - These parameters are frequently targeted by automated '
        'scanners looking for inclusion vulnerabilities.',
    commonFalsePositives: [
      'File browser applications',
      'URL redirect parameters',
      'External resource references',
    ],
  ),
  '931120': CrsRuleDetailInfo(
    title: 'Possible RFI Attack: URL Payload with Trailing Question Mark',
    description:
        'Detects RFI attempts using trailing question marks to truncate '
        'file extensions or add parameters to included files.',
    importance:
        'High - Trailing question mark is a common evasion technique.',
    commonFalsePositives: [
      'URLs with query strings in parameters',
    ],
  ),
  '931130': CrsRuleDetailInfo(
    title: 'Possible RFI Attack: Off-Domain Reference/Link',
    description:
        'Detects requests containing references to external domains that '
        'could be used for remote file inclusion.',
    importance:
        'High - Off-domain references in include paths are suspicious.',
    commonFalsePositives: [
      'Single sign-on (SSO) redirects',
      'External API integrations',
      'Social sharing features',
    ],
  ),

  // ============================================
  // PHP Injection Rules (933xxx)
  // ============================================
  '933100': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: Opening/Closing Tag Found',
    description:
        'Detects PHP opening tags (<?php, <?, <%=) in request data that '
        'could indicate code injection attempts.',
    importance:
        'Critical - PHP tags in input can lead to server-side code execution.',
    commonFalsePositives: [
      'Code submission forms',
      'Developer tools',
      'CMS with code editing features',
    ],
  ),
  '933110': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: PHP Script File Upload Found',
    description:
        'Detects attempts to upload files with PHP extensions (.php, .phtml, '
        '.php5) that could be executed on the server.',
    importance:
        'Critical - Uploaded PHP files can provide a backdoor for attackers.',
    commonFalsePositives: [
      'Legitimate code file uploads in developer tools',
      'CMS theme/plugin uploads',
    ],
  ),
  '933120': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: Configuration Directive Found',
    description:
        'Detects PHP configuration directives like ini_set, disable_functions '
        'that could be used to modify PHP behavior.',
    importance:
        'High - Configuration manipulation can disable security features.',
    commonFalsePositives: [
      'PHP admin panels',
      'Configuration documentation',
    ],
  ),
  '933130': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: Variables Found',
    description:
        r'Detects PHP superglobals like $_GET, $_POST, $_SERVER, $_REQUEST '
        'in request data.',
    importance:
        'High - PHP variables in input can be used for injection.',
    commonFalsePositives: [
      'PHP tutorials and documentation',
      'Code review tools',
    ],
  ),
  '933140': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: I/O Stream Found',
    description:
        'Detects PHP I/O streams like php://input, php://filter that can be '
        'abused to read files or execute code.',
    importance:
        'Critical - PHP wrappers can bypass file inclusion restrictions.',
    commonFalsePositives: [
      'Very rare in legitimate applications',
    ],
  ),
  '933150': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: High-Risk PHP Function Name Found',
    description:
        'Detects high-risk PHP function names like eval, exec, system, '
        'passthru that could execute arbitrary code.',
    importance:
        'Critical - These functions can execute system commands.',
    commonFalsePositives: [
      'Security research content',
      'Programming tutorials',
    ],
  ),
  '933160': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: High-Risk PHP Function Call Found',
    description:
        'Detects actual function call syntax for high-risk PHP functions '
        'including parentheses and arguments.',
    importance:
        'Critical - Complete function calls indicate active exploitation.',
    commonFalsePositives: [
      'Code examples in documentation',
    ],
  ),
  '933170': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: Serialized Object Injection',
    description:
        'Detects PHP serialized objects that could be used for object '
        'injection attacks via unserialize().',
    importance:
        'Critical - Object injection can lead to RCE via magic methods.',
    commonFalsePositives: [
      'Legitimate serialized data (should use JSON instead)',
    ],
  ),
  '933180': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: Variable Function Call Found',
    description:
        r'Detects PHP variable function calls like $func() that can execute '
        'arbitrary functions dynamically.',
    importance:
        'High - Variable functions can bypass function name restrictions.',
    commonFalsePositives: [
      'Complex PHP code submissions',
    ],
  ),
  '933190': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: PHP Closing Tag Found',
    description:
        'Detects PHP closing tags (?>) in unexpected contexts.',
    importance:
        'Medium - Closing tags may indicate injection attempts.',
    commonFalsePositives: [
      'PHP code snippets in content',
    ],
  ),
  '933200': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: PHP Wrappers',
    description:
        'Detects PHP stream wrappers like data://, expect://, phar:// '
        'that can be used for code execution.',
    importance:
        'Critical - Stream wrappers enable various attack techniques.',
    commonFalsePositives: [
      'Legitimate data URIs',
    ],
  ),
  '933210': CrsRuleDetailInfo(
    title: 'PHP Injection Attack: Variable Function Prevent Bypass',
    description:
        'Additional detection for variable function bypass techniques.',
    importance:
        'High - Covers evasion attempts for variable functions.',
    commonFalsePositives: [
      'Obfuscated PHP code',
    ],
  ),

  // ============================================
  // Session Fixation Rules (943xxx)
  // ============================================
  '943100': CrsRuleDetailInfo(
    title: 'Possible Session Fixation Attack: Setting Cookie Values in HTML',
    description:
        'Detects attempts to manipulate session cookies through HTML, including '
        'document.cookie access with expires/domain attributes or http-equiv.',
    importance:
        'High - Session fixation allows attackers to hijack user sessions.',
    commonFalsePositives: [
      'JavaScript cookie management libraries',
      'Cookie consent banners',
    ],
  ),
  '943110': CrsRuleDetailInfo(
    title: 'Possible Session Fixation Attack: SessionID Parameter with Off-Domain Referer',
    description:
        'Detects session ID parameters (JSESSIONID, PHPSESSID, ASP.NET_SessionId) '
        'when the request comes from an external referrer.',
    importance:
        'High - External referrer with session ID suggests fixation attempt.',
    commonFalsePositives: [
      'Legitimate external links to authenticated pages',
      'Single sign-on flows',
    ],
  ),
  '943120': CrsRuleDetailInfo(
    title: 'Possible Session Fixation Attack: SessionID Parameter with No Referer',
    description:
        'Detects session ID parameters when no Referer header is present, '
        'which may indicate direct session injection.',
    importance:
        'Medium - Missing referer with session ID is suspicious.',
    commonFalsePositives: [
      'Bookmarked authenticated URLs',
      'Privacy-conscious browsers that strip Referer',
      'Direct navigation to authenticated pages',
    ],
  ),

  // ============================================
  // Java Application Attack Rules (944xxx)
  // ============================================
  '944100': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Apache Struts, Oracle WebLogic',
    description:
        'Detects exploitation attempts against Apache Struts OGNL injection '
        'and Oracle WebLogic vulnerabilities.',
    importance:
        'Critical - Struts/WebLogic RCE vulnerabilities are actively exploited.',
    commonFalsePositives: [
      'Java debugging tools',
      'Complex OGNL expressions in legitimate apps',
    ],
  ),
  '944110': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Java Payload Execution',
    description:
        'Detects potential Java payload execution patterns including '
        'class loading and reflection-based attacks.',
    importance:
        'Critical - Java payload execution leads to full system compromise.',
    commonFalsePositives: [
      'Java RMI administration',
      'JMX monitoring',
    ],
  ),
  '944120': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Java Serialization Attack',
    description:
        'Detects Java serialization attacks including common gadget chains '
        'used for remote code execution.',
    importance:
        'Critical - Deserialization attacks are a major Java vulnerability.',
    commonFalsePositives: [
      'Legitimate serialized Java objects',
      'Binary protocol communications',
    ],
  ),
  '944130': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Suspicious Java Classes',
    description:
        'Detects references to dangerous Java classes like Runtime, '
        'ProcessBuilder, and reflection APIs.',
    importance:
        'High - These classes are commonly used in exploitation.',
    commonFalsePositives: [
      'Java stack traces in error responses',
      'Developer debugging',
    ],
  ),
  '944200': CrsRuleDetailInfo(
    title: 'Exploitation of Java Deserialization Apache Commons',
    description:
        'Detects Apache Commons Collections gadget chains and similar '
        'deserialization attack patterns.',
    importance:
        'Critical - Commons Collections is a widely-exploited gadget chain.',
    commonFalsePositives: [
      'Legitimate use of Commons Collections classes',
    ],
  ),
  '944210': CrsRuleDetailInfo(
    title: 'Possible Use of Java Serialization',
    description:
        'Detects Java serialization magic bytes and object stream patterns.',
    importance:
        'Medium - Serialization detection may prevent unknown gadgets.',
    commonFalsePositives: [
      'Binary file uploads',
      'Java RPC protocols',
    ],
  ),
  '944240': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Log4j (CVE-2021-44228, CVE-2021-45046)',
    description:
        r'Detects Log4Shell exploitation attempts using ${jndi:ldap://}, '
        r'${jndi:rmi://} and other JNDI lookup patterns.',
    importance:
        'Critical - Log4Shell affected millions of servers worldwide and is '
        'actively exploited. This is one of the most severe vulnerabilities.',
    commonFalsePositives: [
      'Legitimate logging containing these patterns',
      'Security research and testing',
    ],
  ),
  '944250': CrsRuleDetailInfo(
    title: 'Remote Command Execution: Suspicious Java Method Detected',
    description:
        'Detects suspicious Java method invocations commonly used in attacks.',
    importance:
        'High - Method-level detection for Java exploitation.',
    commonFalsePositives: [
      'Java debugging and profiling',
    ],
  ),
};
