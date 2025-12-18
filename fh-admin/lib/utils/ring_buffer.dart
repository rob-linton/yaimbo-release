/// A fixed-size circular buffer for efficient time-series data storage.
///
/// - O(1) add operation
/// - O(n) toList() returns items in chronological order
/// - Memory-efficient for long-running sessions
class RingBuffer<T> {
  final int capacity;
  final List<T?> _buffer;
  int _head = 0; // Points to the next write position
  int _count = 0;

  /// Create a ring buffer with the specified capacity.
  RingBuffer(this.capacity) : _buffer = List.filled(capacity, null);

  /// Add an item to the buffer. If full, overwrites the oldest item.
  void add(T item) {
    _buffer[_head] = item;
    _head = (_head + 1) % capacity;
    if (_count < capacity) {
      _count++;
    }
  }

  /// Get all items in chronological order (oldest first).
  List<T> toList() {
    if (_count == 0) return [];

    final result = <T>[];
    final start = _count < capacity ? 0 : _head;

    for (var i = 0; i < _count; i++) {
      final index = (start + i) % capacity;
      final item = _buffer[index];
      if (item != null) {
        result.add(item);
      }
    }

    return result;
  }

  /// Get the most recent item, or null if empty.
  T? get last {
    if (_count == 0) return null;
    final lastIndex = (_head - 1 + capacity) % capacity;
    return _buffer[lastIndex];
  }

  /// Get the oldest item, or null if empty.
  T? get first {
    if (_count == 0) return null;
    final firstIndex = _count < capacity ? 0 : _head;
    return _buffer[firstIndex];
  }

  /// Get item at logical index (0 = oldest).
  T? operator [](int index) {
    if (index < 0 || index >= _count) return null;
    final start = _count < capacity ? 0 : _head;
    final actualIndex = (start + index) % capacity;
    return _buffer[actualIndex];
  }

  /// Current number of items in the buffer.
  int get length => _count;

  /// Whether the buffer is empty.
  bool get isEmpty => _count == 0;

  /// Whether the buffer is not empty.
  bool get isNotEmpty => _count > 0;

  /// Whether the buffer is at capacity.
  bool get isFull => _count == capacity;

  /// Clear all items from the buffer.
  void clear() {
    _buffer.fillRange(0, capacity, null);
    _head = 0;
    _count = 0;
  }

  /// Get the last n items (most recent first).
  List<T> lastN(int n) {
    if (_count == 0 || n <= 0) return [];
    final take = n > _count ? _count : n;
    final result = <T>[];

    for (var i = 0; i < take; i++) {
      final index = (_head - 1 - i + capacity) % capacity;
      final item = _buffer[index];
      if (item != null) {
        result.add(item);
      }
    }

    return result;
  }

  /// Extract double values from items using a selector function.
  /// Useful for chart data extraction.
  List<double> extractDoubles(double Function(T) selector) {
    return toList().map(selector).toList();
  }

  /// Get a snapshot of the buffer state (for debugging).
  @override
  String toString() {
    return 'RingBuffer(capacity: $capacity, count: $_count, head: $_head)';
  }
}
