import 'package:flutter_riverpod/flutter_riverpod.dart';

/// State for the AI drawer (right-side panel).
class AiDrawerState {
  /// Whether the drawer is currently open.
  final bool isOpen;

  /// Whether the drawer is currently animating (opening/closing).
  final bool isAnimating;

  /// Width of the drawer in pixels.
  final double width;

  /// Minimum width for responsive collapse.
  static const double minWidth = 360.0;

  /// Default width.
  static const double defaultWidth = 400.0;

  /// Maximum width.
  static const double maxWidth = 500.0;

  const AiDrawerState({
    this.isOpen = false,
    this.isAnimating = false,
    this.width = defaultWidth,
  });

  AiDrawerState copyWith({
    bool? isOpen,
    bool? isAnimating,
    double? width,
  }) {
    return AiDrawerState(
      isOpen: isOpen ?? this.isOpen,
      isAnimating: isAnimating ?? this.isAnimating,
      width: width ?? this.width,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AiDrawerState &&
        other.isOpen == isOpen &&
        other.isAnimating == isAnimating &&
        other.width == width;
  }

  @override
  int get hashCode => Object.hash(isOpen, isAnimating, width);
}

/// Notifier for managing the AI drawer state.
class AiDrawerNotifier extends StateNotifier<AiDrawerState> {
  AiDrawerNotifier() : super(const AiDrawerState());

  /// Opens the drawer.
  void open() {
    if (!state.isOpen) {
      state = state.copyWith(isOpen: true, isAnimating: true);
    }
  }

  /// Closes the drawer.
  void close() {
    if (state.isOpen) {
      state = state.copyWith(isOpen: false, isAnimating: true);
    }
  }

  /// Toggles the drawer open/closed.
  void toggle() {
    state = state.copyWith(isOpen: !state.isOpen, isAnimating: true);
  }

  /// Called when animation completes.
  void animationComplete() {
    state = state.copyWith(isAnimating: false);
  }

  /// Sets the drawer width (for responsive sizing).
  void setWidth(double width) {
    final clampedWidth = width.clamp(
      AiDrawerState.minWidth,
      AiDrawerState.maxWidth,
    );
    if (state.width != clampedWidth) {
      state = state.copyWith(width: clampedWidth);
    }
  }
}

/// Provider for the AI drawer state.
final aiDrawerProvider =
    StateNotifierProvider<AiDrawerNotifier, AiDrawerState>((ref) {
  return AiDrawerNotifier();
});

/// Convenience provider for checking if drawer is open.
final isAiDrawerOpenProvider = Provider<bool>((ref) {
  return ref.watch(aiDrawerProvider).isOpen;
});

/// Convenience provider for drawer width.
final aiDrawerWidthProvider = Provider<double>((ref) {
  return ref.watch(aiDrawerProvider).width;
});
