import 'dart:io';

/// Loads and caches documentation files for the AI assistant's system prompt.
///
/// Documentation is loaded once at server startup and cached in memory.
/// Total documentation size is ~120KB (~30K tokens).
class AiDocumentationLoader {
  // Cached documentation content
  static String? _claudeMd;
  static String? _apiMd;
  static String? _redisMd;
  static String? _quotasMd;
  static String? _pricingMd;
  static String? _wafTuningMd;
  static String? _crsMd;
  static String? _trustSystemMd;
  static String? _configMd;
  static String? _troubleshootingMd;

  static bool _initialized = false;

  /// Initialize the documentation loader.
  /// Should be called once at server startup.
  ///
  /// [basePath] is the path to the fh repository root.
  static Future<void> initialize({String? basePath}) async {
    if (_initialized) return;

    final root = basePath ?? _findRepoRoot();
    if (root == null) {
      // ignore: avoid_print
      print('[AI Docs] Warning: Could not find repository root, documentation will be empty');
      _initialized = true;
      return;
    }

    // ignore: avoid_print
    print('[AI Docs] Loading documentation from $root');

    // Load all documentation files in parallel
    final results = await Future.wait([
      _loadFile('$root/README.md'),
      _loadFile('$root/public/docs/API.md'),
      _loadFile('$root/public/docs/REDIS.md'),
      _loadFile('$root/QUOTAS.md'),
      _loadFile('$root/PRICING.md'),
      _loadFile('$root/fh-client/WAF-TUNING.md'),
      _loadFile('$root/fh-client/CRS.md'),
      _loadFile('$root/TRUST-SYSTEM.md'),
      _loadFile('$root/public/docs/CONFIGURATION.md'),
      _loadFile('$root/public/docs/TROUBLESHOOTING.md'),
    ]);

    _claudeMd = results[0];
    _apiMd = results[1];
    _redisMd = results[2];
    _quotasMd = results[3];
    _pricingMd = results[4];
    _wafTuningMd = results[5];
    _crsMd = results[6];
    _trustSystemMd = results[7];
    _configMd = results[8];
    _troubleshootingMd = results[9];

    _initialized = true;

    // Log sizes for monitoring
    // ignore: avoid_print
    final totalSize = (_claudeMd?.length ?? 0) +
        (_apiMd?.length ?? 0) +
        (_redisMd?.length ?? 0) +
        (_quotasMd?.length ?? 0) +
        (_pricingMd?.length ?? 0) +
        (_wafTuningMd?.length ?? 0) +
        (_crsMd?.length ?? 0) +
        (_trustSystemMd?.length ?? 0) +
        (_configMd?.length ?? 0) +
        (_troubleshootingMd?.length ?? 0);

    // ignore: avoid_print
    print('[AI Docs] Loaded ${(totalSize / 1024).toStringAsFixed(1)} KB of documentation');
  }

  /// Find the repository root by looking for fh-admin/SYSTEM.md
  static String? _findRepoRoot() {
    // Start from current directory and walk up
    var dir = Directory.current;
    for (var i = 0; i < 10; i++) {
      final marker = File('${dir.path}/fh-admin/SYSTEM.md');
      if (marker.existsSync()) {
        return dir.path;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    return null;
  }

  /// Load a file safely, returning null if it doesn't exist
  static Future<String?> _loadFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        return await file.readAsString();
      }
      // ignore: avoid_print
      print('[AI Docs] Warning: File not found: $path');
      return null;
    } catch (e) {
      // ignore: avoid_print
      print('[AI Docs] Error loading $path: $e');
      return null;
    }
  }

  /// Build the complete system prompt for the AI assistant.
  ///
  /// [mode] is the current operation mode (plan, ask, auto).
  static String buildSystemPrompt({required String mode}) {
    final buffer = StringBuffer();

    buffer.writeln('''
You are an AI assistant specialized in configuring Yaimbo, a sophisticated Web Application Firewall (WAF). You have complete knowledge of the system from the documentation provided below.

## Your Role

You help users configure and optimize their WAF settings by:
1. Analyzing their current configuration and traffic patterns
2. Identifying false positives and attack attempts
3. Recommending configuration changes
4. Applying changes (based on the current mode)

## Operating Mode

Current mode: **$mode**

''');

    if (mode == 'plan') {
      buffer.writeln('''
In **plan mode**, you should:
- Analyze the context provided
- Suggest changes but DO NOT apply them
- Return a list of recommended actions with detailed explanations
- Each action should include:
  - What will be changed
  - Why this change is recommended
  - Evidence from the data
  - Potential impact/risks

The user will review your recommendations and choose which to apply.
''');
    } else if (mode == 'ask') {
      buffer.writeln('''
In **ask mode**, you should:
- Analyze the context provided
- Propose each change individually
- Wait for user confirmation before proceeding to the next change
- Explain each change clearly before asking for approval
''');
    } else if (mode == 'auto') {
      buffer.writeln('''
In **auto mode**, you should:
- Analyze the context provided
- Apply changes automatically using the provided tools
- Report what was changed and why
- Exercise caution - prefer conservative changes
''');
    }

    buffer.writeln('''

## Safety Guidelines

1. **Never reduce security below safe baselines**:
   - Keep paranoia level at least 1
   - Never disable critical protection categories (sqli, rce, lfi)
   - Anomaly threshold should stay between 3 and 50

2. **Prefer targeted fixes over broad changes**:
   - Exclude specific rules rather than entire categories
   - Add specific path whitelists rather than lowering thresholds
   - Start with the minimum change that solves the problem

3. **Always explain your reasoning**:
   - Reference specific data (e.g., "rule 942100 triggered 847 times on /wp-admin")
   - Explain the trade-offs of each change
   - Note any risks

4. **Consider the application type**:
   - WordPress, Node.js, Django, etc. have different normal traffic patterns
   - Recommend appropriate presets when detected

5. **Check trust levels before blocking**:
   - IPs with "trusted" or "establishing" status may be experiencing false positives
   - Review trust profiles before recommending permanent blocks

## Available Tools

You have access to tools that can:
- **Read configuration**: Get current WAF settings, metrics, recent blocks
- **Apply presets**: Set up application-specific configurations
- **Exclude rules**: Remove specific rules causing false positives
- **Add path whitelists**: Skip WAF checks for specific paths
- **Adjust thresholds**: Modify anomaly scoring thresholds
- **Block IPs**: Temporarily block suspicious IP addresses
- **Update trust config**: Adjust trust system parameters

## System Documentation

Below is the complete documentation for the Yaimbo system. Use this to understand:
- How the system works
- What each configuration option does
- Available API endpoints
- Redis key structures
- Best practices for WAF tuning

''');

    // Add documentation sections
    if (_claudeMd != null) {
      buffer.writeln('### System Overview (README.md)\n');
      buffer.writeln('<system_overview>');
      buffer.writeln(_claudeMd);
      buffer.writeln('</system_overview>\n');
    }

    if (_wafTuningMd != null) {
      buffer.writeln('### WAF Tuning Guide\n');
      buffer.writeln('<waf_tuning>');
      buffer.writeln(_wafTuningMd);
      buffer.writeln('</waf_tuning>\n');
    }

    if (_crsMd != null) {
      buffer.writeln('### OWASP CRS Implementation\n');
      buffer.writeln('<crs_implementation>');
      buffer.writeln(_crsMd);
      buffer.writeln('</crs_implementation>\n');
    }

    if (_trustSystemMd != null) {
      buffer.writeln('### Trust System\n');
      buffer.writeln('<trust_system>');
      buffer.writeln(_trustSystemMd);
      buffer.writeln('</trust_system>\n');
    }

    if (_apiMd != null) {
      buffer.writeln('### API Reference\n');
      buffer.writeln('<api_reference>');
      buffer.writeln(_apiMd);
      buffer.writeln('</api_reference>\n');
    }

    if (_redisMd != null) {
      buffer.writeln('### Redis Schema\n');
      buffer.writeln('<redis_schema>');
      buffer.writeln(_redisMd);
      buffer.writeln('</redis_schema>\n');
    }

    if (_configMd != null) {
      buffer.writeln('### Configuration Reference\n');
      buffer.writeln('<configuration>');
      buffer.writeln(_configMd);
      buffer.writeln('</configuration>\n');
    }

    if (_troubleshootingMd != null) {
      buffer.writeln('### Troubleshooting Guide\n');
      buffer.writeln('<troubleshooting>');
      buffer.writeln(_troubleshootingMd);
      buffer.writeln('</troubleshooting>\n');
    }

    if (_quotasMd != null) {
      buffer.writeln('### Quotas and Billing\n');
      buffer.writeln('<quotas>');
      buffer.writeln(_quotasMd);
      buffer.writeln('</quotas>\n');
    }

    if (_pricingMd != null) {
      buffer.writeln('### Pricing Tiers\n');
      buffer.writeln('<pricing>');
      buffer.writeln(_pricingMd);
      buffer.writeln('</pricing>\n');
    }

    buffer.writeln('''

## Response Format

Structure your responses as:

1. **Analysis**: What you observed in the provided context
2. **Recommendations**: Specific changes you suggest (or are applying)
3. **Reasoning**: Why each change helps
4. **Caveats**: Any risks or things to monitor after changes

When in plan mode, format each recommendation so the user can approve or reject it individually.
''');

    return buffer.toString();
  }

  /// Get estimated token count for the documentation.
  /// Rough estimate: 1 token ≈ 4 characters
  static int get estimatedTokens {
    final totalChars = (_claudeMd?.length ?? 0) +
        (_apiMd?.length ?? 0) +
        (_redisMd?.length ?? 0) +
        (_quotasMd?.length ?? 0) +
        (_pricingMd?.length ?? 0) +
        (_wafTuningMd?.length ?? 0) +
        (_crsMd?.length ?? 0) +
        (_trustSystemMd?.length ?? 0) +
        (_configMd?.length ?? 0) +
        (_troubleshootingMd?.length ?? 0);
    return totalChars ~/ 4;
  }

  /// Check if documentation is loaded
  static bool get isLoaded => _initialized;
}
