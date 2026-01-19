// SecRule Parser for OWASP Core Rule Set (CRS)
//
// Parses ModSecurity SecRule syntax from .conf files and outputs JSON
// rule definitions suitable for storage in Redis and evaluation by
// the Rust fh-client WAF engine.
//
// SecRule syntax: SecRule VARIABLES "OPERATOR" "ACTIONS"
//
// Handles:
// - Multi-line rules (backslash continuation)
// - Chained rules (`chain` action)
// - Variable exclusions (`!REQUEST_COOKIES:/__utm/`)
// - Transformation stacking (`t:none,t:urlDecodeUni`)
// - Paranoia level extraction from tags
// - @pmFromFile expansion (reads .data files and inlines patterns)

import 'dart:io';

/// Parsed SecRule ready for JSON serialization
class ParsedRule {
  final String id;
  final int phase;
  final List<ParsedVariable> variables;
  final String operatorType;
  final String operatorValue;
  final bool operatorNegated;
  final List<String> transformations;
  final String action; // block, pass, score, allow
  final String severity;
  final int scoreDelta;
  final String category;
  final int paranoiaLevel;
  final String msg;
  final List<String> tags;
  final ParsedRule? chainNext;

  ParsedRule({
    required this.id,
    required this.phase,
    required this.variables,
    required this.operatorType,
    required this.operatorValue,
    this.operatorNegated = false,
    required this.transformations,
    required this.action,
    required this.severity,
    required this.scoreDelta,
    required this.category,
    required this.paranoiaLevel,
    required this.msg,
    required this.tags,
    this.chainNext,
  });

  /// Calculate the performance tier for this rule
  /// Returns 'essential', 'balanced', or 'comprehensive'
  String get performanceTier {
    final cost = _operatorCost;
    final varCount = variables.length;
    final hasChain = chainNext != null;

    // Comprehensive tier indicators
    if (cost >= 150) return 'comprehensive';
    if (_isCharacterAnomalyRule) return 'comprehensive';
    if (paranoiaLevel >= 3) return 'comprehensive';

    // Protocol and disclosure rules are comprehensive-only
    // - Protocol rules use tx.* variables (e.g., %{tx.allowed_http_versions}) that
    //   require ModSecurity transaction variables which aren't fully supported.
    // - Disclosure rules detect error messages and source code leakage which
    //   can trigger on legitimate application responses.
    // Both cause high false positive rates on legitimate traffic.
    if (category == 'protocol' || category == 'disclosure') return 'comprehensive';

    // Essential tier requirements
    if (cost < 50 &&
        varCount <= 3 &&
        !hasChain &&
        paranoiaLevel == 1 &&
        _isHighSeverity) {
      return 'essential';
    }

    // Everything else is balanced
    return 'balanced';
  }

  /// Calculate operator cost (matches Rust implementation)
  /// Note: operatorType is stored WITHOUT the @ prefix (e.g., "detectsqli" not "@detectsqli")
  int get _operatorCost {
    switch (operatorType.toLowerCase()) {
      case 'eq':
      case 'ge':
      case 'gt':
      case 'le':
      case 'lt':
        return 5;
      case 'streq':
        return 10;
      case 'beginswith':
      case 'endswith':
        return 12;
      case 'contains':
      case 'within':
        return 15;
      case 'validateutf8':
        return 20;
      case 'validatebyterange':
        return 22;
      case 'validateurlencoding':
        return 25;
      case 'pm':
      case 'pmfromfile':
        return 50;
      case 'ipmatch':
        return 60;
      case 'rx':
        // Regex cost scales with pattern complexity
        final base = 100;
        final lenCost = operatorValue.length ~/ 10;
        final complexity = _regexComplexity;
        return base + lenCost + complexity;
      case 'detectsqli':
      case 'detectxss':
        return 200;
      default:
        return 30;
    }
  }

  /// Estimate regex complexity
  int get _regexComplexity {
    var score = 0;
    final pattern = operatorValue;

    if (pattern.contains('.*')) score += 20;
    if (pattern.contains('.+')) score += 15;
    if (pattern.contains('.*?') || pattern.contains('.+?')) score += 10;

    // Count alternations
    score += '|'.allMatches(pattern).length * 5;

    // Lookahead/lookbehind
    if (pattern.contains('(?=') || pattern.contains('(?!')) score += 30;
    if (pattern.contains('(?<=') || pattern.contains('(?<!')) score += 40;

    return score;
  }

  /// Check if this is a character anomaly rule
  bool get _isCharacterAnomalyRule {
    return ['942420', '942430', '942431', '942432'].contains(id);
  }

  /// Check if this is a high severity rule (Critical or Error)
  bool get _isHighSeverity {
    final s = severity.toUpperCase();
    return s == 'CRITICAL' || s == 'ERROR';
  }

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      'id': id,
      'phase': phase,
      'variables': variables.map((v) => v.toJson()).toList(),
      'operator_type': operatorType,
      'operator_value': operatorValue,
      'operator_negated': operatorNegated,
      'transformations': transformations,
      'action': action,
      'severity': severity,
      'score_delta': scoreDelta,
      'category': category,
      'paranoia_level': paranoiaLevel,
      'msg': msg,
      'tags': tags,
      'performance_tier': performanceTier, // Add tier to JSON
    };
    if (chainNext != null) {
      json['chain_next'] = chainNext!.toJson();
    }
    return json;
  }
}

/// Parsed variable specification
class ParsedVariable {
  final String name;
  final String? selector; // For REQUEST_HEADERS:User-Agent
  final bool negated; // For !REQUEST_COOKIES:__utm
  final String? regexSelector; // For /pattern/

  ParsedVariable({
    required this.name,
    this.selector,
    this.negated = false,
    this.regexSelector,
  });

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{'name': name};
    if (selector != null) json['selector'] = selector;
    if (negated) json['negated'] = true;
    if (regexSelector != null) json['regex_selector'] = regexSelector;
    return json;
  }
}

/// CRS Parser for ModSecurity SecRule syntax
class CrsParser {
  // Track the current file being parsed for error messages
  String _currentFile = '';

  // Directory containing .data files for @pmFromFile expansion
  String? dataFilesDir;

  // Cache of loaded .data files
  final Map<String, List<String>> _dataFileCache = {};

  /// Get count of expanded data files (for logging)
  int get dataFilesExpandedCount => _dataFileCache.length;

  // Statistics
  int rulesTotal = 0;
  int rulesSkipped = 0;
  int rulesParsed = 0;
  Map<String, int> rulesByCategory = {};
  List<String> warnings = [];

  /// Parse a CRS .conf file content
  List<ParsedRule> parseFile(String content, String filename) {
    _currentFile = filename;
    final rules = <ParsedRule>[];

    // Join multi-line rules (backslash continuation)
    final joinedContent = _joinMultilineRules(content);

    // Extract SecRule directives
    final rulePattern = RegExp(
      r'SecRule\s+([^\s]+)\s+"([^"]*(?:\\.[^"]*)*)"\s+"([^"]*(?:\\.[^"]*)*)"',
      multiLine: true,
      dotAll: true,
    );

    for (final match in rulePattern.allMatches(joinedContent)) {
      rulesTotal++;
      try {
        final variablesStr = match.group(1)!;
        final operatorStr = match.group(2)!;
        final actionsStr = match.group(3)!;

        final rule = _parseRule(variablesStr, operatorStr, actionsStr);
        if (rule != null) {
          rules.add(rule);
          rulesParsed++;
          rulesByCategory[rule.category] =
              (rulesByCategory[rule.category] ?? 0) + 1;
        } else {
          rulesSkipped++;
        }
      } catch (e) {
        rulesSkipped++;
        warnings.add('$_currentFile: Failed to parse rule: $e');
      }
    }

    return rules;
  }

  /// Join multi-line rules that use backslash continuation
  String _joinMultilineRules(String content) {
    // Remove comments (but not inside quoted strings)
    final lines = content.split('\n');
    final cleanedLines = <String>[];

    for (var line in lines) {
      // Skip comment lines
      if (line.trimLeft().startsWith('#')) continue;

      // Remove inline comments (naive approach - doesn't handle quotes perfectly)
      final commentIdx = line.indexOf(' #');
      if (commentIdx > 0) {
        line = line.substring(0, commentIdx);
      }

      cleanedLines.add(line);
    }

    // Join lines ending with backslash
    final result = StringBuffer();
    final pending = StringBuffer();

    for (final line in cleanedLines) {
      if (line.trimRight().endsWith('\\')) {
        pending.write(line.trimRight().substring(0, line.trimRight().length - 1));
        pending.write(' ');
      } else {
        pending.write(line);
        result.writeln(pending.toString().trim());
        pending.clear();
      }
    }

    if (pending.isNotEmpty) {
      result.writeln(pending.toString().trim());
    }

    return result.toString();
  }

  /// Parse a single SecRule
  ParsedRule? _parseRule(
    String variablesStr,
    String operatorStr,
    String actionsStr,
  ) {
    // Parse variables
    final variables = _parseVariables(variablesStr);
    if (variables.isEmpty) return null;

    // Parse operator
    final (operatorType, operatorValue, operatorNegated) =
        _parseOperator(operatorStr);
    if (operatorType == null) return null;

    // Skip unsupported operators
    if (_isUnsupportedOperator(operatorType)) {
      return null;
    }

    // Parse actions - returns (map, tags) tuple since tags can have multiple values
    final (actions, tags) = _parseActions(actionsStr);

    // Extract key action values
    final id = actions['id'] ?? '';
    if (id.isEmpty) return null; // Rules without ID are skipped

    final phase = int.tryParse(actions['phase'] ?? '2') ?? 2;
    final transformations = _parseTransformations(actions);
    final action = _determineAction(actions);
    final severity = actions['severity'] ?? 'NOTICE';
    final scoreDelta = _parseScoreDelta(actions);
    final msg = actions['msg'] ?? '';
    final category = _determineCategory(id, tags);
    final paranoiaLevel = _determineParanoiaLevel(tags);

    // Check for chain - if chained, we'll handle it at a higher level
    final isChained = actions['chain'] != null;

    return ParsedRule(
      id: id,
      phase: phase,
      variables: variables,
      operatorType: operatorType,
      operatorValue: operatorValue,
      operatorNegated: operatorNegated,
      transformations: transformations,
      action: isChained ? 'chain' : action,
      severity: severity.toUpperCase(),
      scoreDelta: scoreDelta,
      category: category,
      paranoiaLevel: paranoiaLevel,
      msg: msg,
      tags: tags,
    );
  }

  /// Parse variable specification
  List<ParsedVariable> _parseVariables(String variablesStr) {
    final variables = <ParsedVariable>[];

    // Split by | but handle quoted strings
    final parts = _splitVariables(variablesStr);

    for (final part in parts) {
      final variable = _parseVariable(part.trim());
      if (variable != null) {
        variables.add(variable);
      }
    }

    return variables;
  }

  /// Split variables by | respecting parentheses and quotes
  List<String> _splitVariables(String str) {
    final result = <String>[];
    var depth = 0;
    var current = StringBuffer();
    var inRegex = false;

    for (var i = 0; i < str.length; i++) {
      final c = str[i];

      if (c == '/' && !inRegex) {
        inRegex = true;
        current.write(c);
      } else if (c == '/' && inRegex) {
        inRegex = false;
        current.write(c);
      } else if (c == '(' && !inRegex) {
        depth++;
        current.write(c);
      } else if (c == ')' && !inRegex) {
        depth--;
        current.write(c);
      } else if (c == '|' && depth == 0 && !inRegex) {
        if (current.isNotEmpty) {
          result.add(current.toString());
          current.clear();
        }
      } else {
        current.write(c);
      }
    }

    if (current.isNotEmpty) {
      result.add(current.toString());
    }

    return result;
  }

  /// Parse a single variable
  ParsedVariable? _parseVariable(String varStr) {
    if (varStr.isEmpty) return null;

    var negated = false;
    var str = varStr;

    // Check for negation
    if (str.startsWith('!')) {
      negated = true;
      str = str.substring(1);
    }

    // Check for regex selector /pattern/
    if (str.contains(':/')) {
      final match = RegExp(r'^([^:]+):/(.+)/$').firstMatch(str);
      if (match != null) {
        return ParsedVariable(
          name: match.group(1)!,
          regexSelector: match.group(2),
          negated: negated,
        );
      }
    }

    // Check for simple selector :name
    if (str.contains(':')) {
      final colonIdx = str.indexOf(':');
      final name = str.substring(0, colonIdx);
      final selector = str.substring(colonIdx + 1);
      return ParsedVariable(
        name: name,
        selector: selector,
        negated: negated,
      );
    }

    // Handle variable count &VARIABLE
    if (str.startsWith('&')) {
      str = str.substring(1);
      return ParsedVariable(
        name: str,
        selector: '&', // Special marker for count
        negated: negated,
      );
    }

    return ParsedVariable(name: str, negated: negated);
  }

  /// Load patterns from a .data file for @pmFromFile expansion
  List<String> _loadDataFile(String filename) {
    // Check cache first
    if (_dataFileCache.containsKey(filename)) {
      return _dataFileCache[filename]!;
    }

    if (dataFilesDir == null) {
      warnings.add('$_currentFile: Cannot expand @pmFromFile $filename - dataFilesDir not set');
      return [];
    }

    final filePath = '$dataFilesDir/$filename';
    final file = File(filePath);

    if (!file.existsSync()) {
      warnings.add('$_currentFile: Data file not found: $filePath');
      return [];
    }

    try {
      final content = file.readAsStringSync();
      final patterns = <String>[];

      for (var line in content.split('\n')) {
        line = line.trim();
        // Skip empty lines and comments
        if (line.isEmpty || line.startsWith('#')) continue;
        patterns.add(line);
      }

      _dataFileCache[filename] = patterns;
      return patterns;
    } catch (e) {
      warnings.add('$_currentFile: Failed to read data file $filename: $e');
      return [];
    }
  }

  /// Parse operator string
  (String?, String, bool) _parseOperator(String operatorStr) {
    var negated = false;
    var str = operatorStr.trim();

    // Check for negation
    if (str.startsWith('!')) {
      negated = true;
      str = str.substring(1).trim();
    }

    // Parse @operator pattern
    if (str.startsWith('@')) {
      final spaceIdx = str.indexOf(' ');
      if (spaceIdx > 0) {
        final op = str.substring(1, spaceIdx).toLowerCase();
        var value = str.substring(spaceIdx + 1).trim();

        // Expand @pmFromFile to @pm with inlined patterns
        if (op == 'pmfromfile') {
          final patterns = _loadDataFile(value);
          if (patterns.isNotEmpty) {
            // Convert to @pm operator with space-separated patterns
            // The @pm operator uses space-separated values
            return ('pm', patterns.join(' '), negated);
          }
          // If file couldn't be loaded, return original (will be skipped)
          return ('pmfromfile', value, negated);
        }

        return (op, value, negated);
      } else {
        // Operator without value (e.g., @detectSQLi)
        final op = str.substring(1).toLowerCase();
        return (op, '', negated);
      }
    }

    // Default operator is @rx (regex)
    return ('rx', str, negated);
  }

  /// Check if operator is unsupported
  bool _isUnsupportedOperator(String op) {
    const unsupported = {
      'inspectfile', // Requires filesystem access
      'fuzzyhash', // Requires ssdeep
      'rbl', // Requires DNS lookups
      'geoLookup', // Handled separately
      'verifyCC', // Credit card validation
      'verifySSN', // SSN validation
    };
    return unsupported.contains(op.toLowerCase());
  }

  /// Parse actions string into map and tags list
  /// Returns (actions map, tags list) - tags are separated because there can be multiple
  (Map<String, String?>, List<String>) _parseActions(String actionsStr) {
    final actions = <String, String?>{};
    final tags = <String>[];

    // Parse action:value pairs, handling quoted values
    var i = 0;
    while (i < actionsStr.length) {
      // Skip whitespace and commas
      while (i < actionsStr.length &&
          (actionsStr[i] == ' ' || actionsStr[i] == ',')) {
        i++;
      }
      if (i >= actionsStr.length) break;

      // Find action name
      final nameStart = i;
      while (i < actionsStr.length &&
          actionsStr[i] != ':' &&
          actionsStr[i] != ',' &&
          actionsStr[i] != ' ') {
        i++;
      }
      final name = actionsStr.substring(nameStart, i);
      if (name.isEmpty) continue;

      // Check for value
      if (i < actionsStr.length && actionsStr[i] == ':') {
        i++; // Skip colon

        // Parse value (possibly quoted)
        String value;
        if (i < actionsStr.length && actionsStr[i] == "'") {
          // Quoted value
          i++; // Skip opening quote
          final valueStart = i;
          while (i < actionsStr.length && actionsStr[i] != "'") {
            if (actionsStr[i] == '\\' && i + 1 < actionsStr.length) {
              i += 2; // Skip escaped char
            } else {
              i++;
            }
          }
          value = actionsStr.substring(valueStart, i);
          if (i < actionsStr.length) i++; // Skip closing quote
        } else {
          // Unquoted value
          final valueStart = i;
          while (i < actionsStr.length &&
              actionsStr[i] != ',' &&
              actionsStr[i] != ' ') {
            i++;
          }
          value = actionsStr.substring(valueStart, i);
        }
        // Collect tags separately since there can be multiple
        if (name == 'tag') {
          tags.add(value);
        } else {
          actions[name] = value;
        }
      } else {
        // Flag action without value
        actions[name] = null;
      }
    }

    return (actions, tags);
  }

  /// Parse transformation list from actions
  List<String> _parseTransformations(Map<String, String?> actions) {
    final transformations = <String>[];

    // Look for t:transformation entries
    for (final entry in actions.entries) {
      if (entry.key == 't' && entry.value != null) {
        transformations.add(entry.value!);
      }
    }

    // Also look for transformation as a key (some formats use this)
    final actionStr = actions.toString();
    final tPattern = RegExp(r't:(\w+)');
    for (final match in tPattern.allMatches(actionStr)) {
      final t = match.group(1)!;
      if (!transformations.contains(t)) {
        transformations.add(t);
      }
    }

    return transformations;
  }

  /// Determine rule action
  String _determineAction(Map<String, String?> actions) {
    if (actions.containsKey('deny') || actions.containsKey('block')) {
      return 'block';
    }
    if (actions.containsKey('allow')) {
      return 'allow';
    }
    if (actions.containsKey('pass')) {
      return 'pass';
    }
    // Default is score (anomaly scoring)
    return 'score';
  }

  /// Parse score delta from actions
  int _parseScoreDelta(Map<String, String?> actions) {
    // Look for setvar:tx.anomaly_score_pl1=+%{tx.critical_anomaly_score}
    for (final entry in actions.entries) {
      if (entry.key == 'setvar' && entry.value != null) {
        final value = entry.value!;
        if (value.contains('anomaly_score')) {
          // Extract score delta
          if (value.contains('critical')) return 5;
          if (value.contains('error')) return 4;
          if (value.contains('warning')) return 3;
          if (value.contains('notice')) return 2;
        }
      }
    }

    // Check severity for score
    final severity = actions['severity']?.toUpperCase() ?? '';
    switch (severity) {
      case 'CRITICAL':
        return 5;
      case 'ERROR':
        return 4;
      case 'WARNING':
        return 3;
      case 'NOTICE':
        return 2;
      default:
        return 0;
    }
  }

  /// Determine category from rule ID and tags
  String _determineCategory(String id, List<String> tags) {
    // Check tags first
    for (final tag in tags) {
      final tagLower = tag.toLowerCase();
      if (tagLower.contains('attack-sqli')) return 'sqli';
      if (tagLower.contains('attack-xss')) return 'xss';
      if (tagLower.contains('attack-rce')) return 'rce';
      if (tagLower.contains('attack-lfi')) return 'lfi';
      if (tagLower.contains('attack-rfi')) return 'rfi';
      if (tagLower.contains('attack-php')) return 'php';
      if (tagLower.contains('attack-java')) return 'java';
      if (tagLower.contains('attack-nodejs')) return 'nodejs';
      if (tagLower.contains('attack-protocol')) return 'protocol';
      if (tagLower.contains('attack-disclosure')) return 'disclosure';
      if (tagLower.contains('attack-reputation')) return 'reputation';
    }

    // Fall back to rule ID prefix
    if (id.startsWith('942')) return 'sqli';
    if (id.startsWith('941')) return 'xss';
    if (id.startsWith('932')) return 'rce';
    if (id.startsWith('930')) return 'lfi';
    if (id.startsWith('931')) return 'rfi';
    if (id.startsWith('933')) return 'php';
    if (id.startsWith('944')) return 'java';
    if (id.startsWith('920') || id.startsWith('921')) return 'protocol';
    if (id.startsWith('950') || id.startsWith('951')) return 'disclosure';
    if (id.startsWith('910')) return 'reputation';

    return 'general';
  }

  /// Determine paranoia level from tags
  int _determineParanoiaLevel(List<String> tags) {
    for (final tag in tags) {
      final tagLower = tag.toLowerCase();
      if (tagLower.contains('paranoia-level/4') ||
          tagLower.contains('paranoia-level-4')) {
        return 4;
      }
      if (tagLower.contains('paranoia-level/3') ||
          tagLower.contains('paranoia-level-3')) {
        return 3;
      }
      if (tagLower.contains('paranoia-level/2') ||
          tagLower.contains('paranoia-level-2')) {
        return 2;
      }
      if (tagLower.contains('paranoia-level/1') ||
          tagLower.contains('paranoia-level-1')) {
        return 1;
      }
    }
    return 1; // Default to PL1
  }

  /// Parse multiple files and link chained rules
  List<ParsedRule> parseFiles(Map<String, String> files) {
    final allRules = <ParsedRule>[];

    for (final entry in files.entries) {
      final rules = parseFile(entry.value, entry.key);
      allRules.addAll(rules);
    }

    // Link chained rules
    return _linkChainedRules(allRules);
  }

  /// Link chained rules together
  List<ParsedRule> _linkChainedRules(List<ParsedRule> rules) {
    final result = <ParsedRule>[];
    ParsedRule? pendingChain;

    for (final rule in rules) {
      if (pendingChain != null) {
        // This rule is chained to the previous one
        final linked = ParsedRule(
          id: pendingChain.id,
          phase: pendingChain.phase,
          variables: pendingChain.variables,
          operatorType: pendingChain.operatorType,
          operatorValue: pendingChain.operatorValue,
          operatorNegated: pendingChain.operatorNegated,
          transformations: pendingChain.transformations,
          action: rule.action, // Use action from final rule in chain
          severity: pendingChain.severity,
          scoreDelta: pendingChain.scoreDelta,
          category: pendingChain.category,
          paranoiaLevel: pendingChain.paranoiaLevel,
          msg: pendingChain.msg,
          tags: pendingChain.tags,
          chainNext: rule,
        );
        result.add(linked);
        pendingChain = null;
      } else if (rule.action == 'chain') {
        pendingChain = rule;
      } else {
        result.add(rule);
      }
    }

    // If there's a dangling chain, add it anyway
    if (pendingChain != null) {
      result.add(pendingChain);
      warnings.add('$_currentFile: Dangling chain for rule ${pendingChain.id}');
    }

    return result;
  }

  /// Get parsing statistics
  Map<String, dynamic> getStats() {
    return {
      'total': rulesTotal,
      'parsed': rulesParsed,
      'skipped': rulesSkipped,
      'by_category': rulesByCategory,
      'warnings': warnings,
    };
  }
}

/// CRS category definition
class CrsCategory {
  final String id;
  final String name;
  final String description;
  final int ruleCount;

  CrsCategory({
    required this.id,
    required this.name,
    required this.description,
    required this.ruleCount,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'rule_count': ruleCount,
      };
}

/// Category definitions
final crsCategories = {
  'sqli': CrsCategory(
    id: 'sqli',
    name: 'SQL Injection',
    description: 'Blocks SQL injection attack patterns (942xxx rules)',
    ruleCount: 0,
  ),
  'xss': CrsCategory(
    id: 'xss',
    name: 'Cross-Site Scripting',
    description: 'Blocks XSS attack vectors (941xxx rules)',
    ruleCount: 0,
  ),
  'rce': CrsCategory(
    id: 'rce',
    name: 'Remote Code Execution',
    description: 'Blocks command injection attacks (932xxx rules)',
    ruleCount: 0,
  ),
  'lfi': CrsCategory(
    id: 'lfi',
    name: 'Local File Inclusion',
    description: 'Blocks path traversal attacks (930xxx rules)',
    ruleCount: 0,
  ),
  'rfi': CrsCategory(
    id: 'rfi',
    name: 'Remote File Inclusion',
    description: 'Blocks remote file inclusion attacks (931xxx rules)',
    ruleCount: 0,
  ),
  'php': CrsCategory(
    id: 'php',
    name: 'PHP Attacks',
    description: 'Blocks PHP-specific attack patterns (933xxx rules)',
    ruleCount: 0,
  ),
  'java': CrsCategory(
    id: 'java',
    name: 'Java Attacks',
    description: 'Blocks Java/Log4j attack patterns (944xxx rules)',
    ruleCount: 0,
  ),
  'protocol': CrsCategory(
    id: 'protocol',
    name: 'Protocol Enforcement',
    description: 'Enforces HTTP protocol compliance (920xxx, 921xxx rules)',
    ruleCount: 0,
  ),
  'disclosure': CrsCategory(
    id: 'disclosure',
    name: 'Information Disclosure',
    description: 'Prevents sensitive data leakage (950xxx, 951xxx rules)',
    ruleCount: 0,
  ),
  'reputation': CrsCategory(
    id: 'reputation',
    name: 'IP Reputation',
    description: 'Blocks known malicious IP addresses (910xxx rules)',
    ruleCount: 0,
  ),
  'general': CrsCategory(
    id: 'general',
    name: 'General Rules',
    description: 'General purpose security rules',
    ruleCount: 0,
  ),
};
