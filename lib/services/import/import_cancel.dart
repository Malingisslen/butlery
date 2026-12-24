import 'dart:async';

/// The cancel switch of one import. It follows the work through the zone, so
/// every network step the import starts can see it without being handed it.
class ImportCancel {
  static const _key = #butleryImportCancel;

  final _done = Completer<void>();

  bool get isCancelled => _done.isCompleted;

  Future<void> get whenCancelled => _done.future;

  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }

  Future<T> run<T>(Future<T> Function() work) =>
      runZoned(work, zoneValues: {_key: this});

  /// The switch of the import this code runs for, or null outside one.
  static ImportCancel? get current => Zone.current[_key] as ImportCancel?;

  static bool get requested => current?.isCancelled ?? false;
}
