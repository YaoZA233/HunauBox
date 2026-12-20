/// Serializes room changes and balance-cache writes for each saved room slot.
///
/// The underlying gateway stores room and balance values under separate keys,
/// so callers must use this coordinator to prevent an old request from writing
/// a balance after a slot has been reassigned to another room.
class ElectricityBalanceCacheCoordinator {
  ElectricityBalanceCacheCoordinator._();

  static final List<Future<void>?> _queues = [null, null];

  static Future<T> run<T>(int slot, Future<T> Function() operation) {
    if (slot < 0 || slot >= _queues.length) {
      throw RangeError.range(slot, 0, _queues.length - 1, 'slot');
    }
    final previous = _queues[slot];
    final next = previous == null
        ? Future<void>.value().then((_) => operation())
        : previous.then((_) => operation());
    late final Future<void> completion;
    completion = next
        .then<void>((_) {}, onError: (Object _, StackTrace _) {})
        .whenComplete(() {
          if (identical(_queues[slot], completion)) _queues[slot] = null;
        });
    _queues[slot] = completion;
    return next;
  }
}
