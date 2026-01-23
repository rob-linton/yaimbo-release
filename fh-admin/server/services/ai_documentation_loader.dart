import 'dart:io';

/// Loads and caches documentation files for the AI assistant's system prompt.
///
/// Documentation is loaded once at server startup and cached in memory.
/// Optimized set: SYSTEM.md, API-AI.md, CRS.md, QUOTAS.md (~15K tokens total)
class AiDocumentationLoader {
  // Cached documentation content (optimized set)
  static String? _systemMd;
  static String? _apiAiMd;
  static String? _crsMd;
  static String? _quotasMd;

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

    // Load optimized documentation files in parallel
    final results = await Future.wait([
      _loadFile('$root/fh-admin/SYSTEM.md'),
      _loadFile('$root/fh-admin/API-AI.md'),
      _loadFile('$root/fh-client/CRS.md'),
      _loadFile('$root/QUOTAS.md'),
    ]);

    _systemMd = results[0];
    _apiAiMd = results[1];
    _crsMd = results[2];
    _quotasMd = results[3];

    _initialized = true;

    // Log sizes for monitoring
    final totalSize = (_systemMd?.length ?? 0) +
        (_apiAiMd?.length ?? 0) +
        (_crsMd?.length ?? 0) +
        (_quotasMd?.length ?? 0);

    // ignore: avoid_print
    print('[AI Docs] Loaded ${(totalSize / 1024).toStringAsFixed(1)} KB of documentation (~${totalSize ~/ 4} tokens)');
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

    // Add SYSTEM.md (operational guidance, safety guidelines, tools)
    if (_systemMd != null) {
      buffer.writeln('<system_guide>');
      buffer.writeln(_systemMd);
      buffer.writeln('</system_guide>\n');
    }

    // Add API-AI.md (WAF-focused API endpoints)
    if (_apiAiMd != null) {
      buffer.writeln('## API Reference (WAF & Security)\n');
      buffer.writeln('<api_reference>');
      buffer.writeln(_apiAiMd);
      buffer.writeln('</api_reference>\n');
    }

    // Add CRS.md (OWASP CRS implementation details)
    if (_crsMd != null) {
      buffer.writeln('## OWASP CRS Implementation\n');
      buffer.writeln('<crs_implementation>');
      buffer.writeln(_crsMd);
      buffer.writeln('</crs_implementation>\n');
    }

    // Add QUOTAS.md (quota system)
    if (_quotasMd != null) {
      buffer.writeln('## Quotas and Billing\n');
      buffer.writeln('<quotas>');
      buffer.writeln(_quotasMd);
      buffer.writeln('</quotas>\n');
    }

    return buffer.toString();
  }

  /// Get estimated token count for the documentation.
  /// Rough estimate: 1 token ≈ 4 characters
  static int get estimatedTokens {
    final totalChars = (_systemMd?.length ?? 0) +
        (_apiAiMd?.length ?? 0) +
        (_crsMd?.length ?? 0) +
        (_quotasMd?.length ?? 0);
    return totalChars ~/ 4;
  }

  /// Check if documentation is loaded
  static bool get isLoaded => _initialized;
}
