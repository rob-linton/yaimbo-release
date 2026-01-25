import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/ai_drawer_provider.dart';

/// Global keyboard shortcuts handler
class KeyboardShortcuts extends StatelessWidget {
  final Widget child;

  const KeyboardShortcuts({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        // Navigation shortcuts
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyD):
            const NavigateIntent('/'),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyD):
            const NavigateIntent('/'),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyT):
            const NavigateIntent('/tenants'),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyT):
            const NavigateIntent('/tenants'),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyM):
            const NavigateIntent('/metrics'),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyM):
            const NavigateIntent('/metrics'),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyR):
            const NavigateIntent('/routes'),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyR):
            const NavigateIntent('/routes'),

        // Action shortcuts
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyK):
            const SearchIntent(),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyK):
            const SearchIntent(),
        LogicalKeySet(LogicalKeyboardKey.escape): const DismissIntent(),

        // Help
        LogicalKeySet(LogicalKeyboardKey.shift, LogicalKeyboardKey.slash):
            const ShowHelpIntent(),

        // AI drawer toggle (Ctrl+/ or Cmd+/)
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.slash):
            const ToggleAiDrawerIntent(),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.slash):
            const ToggleAiDrawerIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          NavigateIntent: NavigateAction(),
          SearchIntent: SearchAction(),
          DismissIntent: DismissAction(),
          ShowHelpIntent: ShowHelpAction(),
          ToggleAiDrawerIntent: ToggleAiDrawerAction(),
        },
        child: child,
      ),
    );
  }
}

/// Intent for navigation
class NavigateIntent extends Intent {
  final String path;
  const NavigateIntent(this.path);
}

/// Action for navigation
class NavigateAction extends Action<NavigateIntent> {
  @override
  void invoke(NavigateIntent intent) {
    final context = primaryFocus?.context;
    if (context != null) {
      context.go(intent.path);
    }
  }
}

/// Intent for opening search
class SearchIntent extends Intent {
  const SearchIntent();
}

/// Action for opening search (can be customized)
class SearchAction extends Action<SearchIntent> {
  @override
  void invoke(SearchIntent intent) {
    // This would trigger a search overlay/dialog
    // For now, we'll focus the first text field if available
    final context = primaryFocus?.context;
    if (context != null) {
      // Could show a command palette here
      _showCommandPalette(context);
    }
  }

  void _showCommandPalette(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => const CommandPaletteDialog(),
    );
  }
}

/// Intent for dismissing dialogs/overlays
class DismissIntent extends Intent {
  const DismissIntent();
}

/// Action for dismiss
class DismissAction extends Action<DismissIntent> {
  @override
  void invoke(DismissIntent intent) {
    final context = primaryFocus?.context;
    if (context != null && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }
}

/// Intent for showing help
class ShowHelpIntent extends Intent {
  const ShowHelpIntent();
}

/// Action for showing help
class ShowHelpAction extends Action<ShowHelpIntent> {
  @override
  void invoke(ShowHelpIntent intent) {
    final context = primaryFocus?.context;
    if (context != null) {
      showDialog(
        context: context,
        builder: (context) => const KeyboardShortcutsHelp(),
      );
    }
  }
}

/// Intent for toggling the AI drawer
class ToggleAiDrawerIntent extends Intent {
  const ToggleAiDrawerIntent();
}

/// Action for toggling the AI drawer
class ToggleAiDrawerAction extends Action<ToggleAiDrawerIntent> {
  @override
  void invoke(ToggleAiDrawerIntent intent) {
    final context = primaryFocus?.context;
    if (context != null) {
      // Find the ProviderScope and toggle the drawer
      final container = ProviderScope.containerOf(context, listen: false);
      container.read(aiDrawerProvider.notifier).toggle();
    }
  }
}

/// Command palette dialog
class CommandPaletteDialog extends StatefulWidget {
  const CommandPaletteDialog({super.key});

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  List<_CommandItem> _filteredCommands = [];

  static final List<_CommandItem> _allCommands = [
    _CommandItem('Go to Dashboard', Icons.dashboard, '/'),
    _CommandItem('Go to Tenants', Icons.business, '/tenants'),
    _CommandItem('Go to Domains', Icons.dns, '/domains'),
    _CommandItem('Go to Routes', Icons.alt_route, '/routes'),
    _CommandItem('Go to Metrics', Icons.analytics, '/metrics'),
    _CommandItem('Create Tenant', Icons.add_business, '/tenants/create'),
  ];

  @override
  void initState() {
    super.initState();
    _filteredCommands = _allCommands;
    _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _filter(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredCommands = _allCommands;
      } else {
        _filteredCommands = _allCommands
            .where((cmd) => cmd.label.toLowerCase().contains(query.toLowerCase()))
            .toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Container(
        width: 500,
        constraints: const BoxConstraints(maxHeight: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                decoration: const InputDecoration(
                  labelText: 'Command',
                  hintText: 'Type a command...',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: _filter,
                onSubmitted: (_) {
                  if (_filteredCommands.isNotEmpty) {
                    Navigator.of(context).pop();
                    context.go(_filteredCommands.first.path);
                  }
                },
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _filteredCommands.length,
                itemBuilder: (context, index) {
                  final cmd = _filteredCommands[index];
                  return ListTile(
                    leading: Icon(cmd.icon),
                    title: Text(cmd.label),
                    onTap: () {
                      Navigator.of(context).pop();
                      context.go(cmd.path);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommandItem {
  final String label;
  final IconData icon;
  final String path;

  _CommandItem(this.label, this.icon, this.path);
}

/// Keyboard shortcuts help dialog
class KeyboardShortcutsHelp extends StatelessWidget {
  const KeyboardShortcutsHelp({super.key});

  @override
  Widget build(BuildContext context) {
    final isMac = Theme.of(context).platform == TargetPlatform.macOS;
    final modifier = isMac ? '⌘' : 'Ctrl';

    return AlertDialog(
      title: const Text('Keyboard Shortcuts'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ShortcutRow('$modifier + K', 'Command palette'),
            _ShortcutRow('$modifier + /', 'Toggle AI Assistant drawer'),
            _ShortcutRow('$modifier + D', 'Go to Dashboard'),
            _ShortcutRow('$modifier + T', 'Go to Tenants'),
            _ShortcutRow('$modifier + R', 'Go to Routes'),
            _ShortcutRow('$modifier + M', 'Go to Metrics'),
            _ShortcutRow('Esc', 'Close dialog'),
            _ShortcutRow('?', 'Show this help'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  final String shortcut;
  final String description;

  const _ShortcutRow(this.shortcut, this.description);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              shortcut,
              style: const TextStyle(
                fontFamily: 'JetBrains Mono, monospace',
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(description)),
        ],
      ),
    );
  }
}
