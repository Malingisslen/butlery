import 'package:butlery/repositories/interfaces/ratings_repository.dart';

/// One instance per sign-in. A key with no published score is also an answer.
/// Simultaneous draws join the existing request for any overlapping dishes.
class PooledMenuRatings {
  final _byKey = <String, Future<PooledStats?>>{};

  Future<Map<String, PooledStats>> read(
    Iterable<String> requested,
    Future<Map<String, PooledStats>> Function(List<String>) fetch,
  ) async {
    final keys = requested.where((key) => key.isNotEmpty).toSet();
    final missing = keys.where((key) => !_byKey.containsKey(key)).toList();
    if (missing.isNotEmpty) {
      final batch = fetch(missing);
      for (final key in missing) {
        _byKey[key] = batch.then((rows) => rows[key]);
      }
    }
    final result = <String, PooledStats>{};
    await Future.wait(
      keys.map((key) async {
        final pending = _byKey[key]!;
        try {
          final score = await pending;
          if (score != null) result[key] = score;
        } catch (_) {
          if (identical(_byKey[key], pending)) _byKey.remove(key);
          rethrow;
        }
      }),
    );
    return result;
  }
}
