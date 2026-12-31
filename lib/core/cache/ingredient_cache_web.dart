import 'package:butlery/core/cache/cache_dao_stub.dart';

/// The shared, admin-managed ingredient registry contains no account data.
/// Keep local tests separate even when they run on the same origin.
class IngredientCache {
  static const _emulated = bool.fromEnvironment('USE_FIREBASE_EMULATOR');
  static const _environment = String.fromEnvironment('ENV');

  final String _key;
  final CacheDao _database;
  final String _scope;

  IngredientCache(
    this._key, {
    CacheDao? database,
    String scope = _emulated ? 'emulator' : 'firebase-$_environment',
  }) : _database = database ?? CacheDao(),
       _scope = scope;

  Future<String?> read() => _database.readIngredientRegistry('$_scope/$_key');

  Future<void> write(String value) =>
      _database.putIngredientRegistry('$_scope/$_key', value);

  Future<void> clear() => _database.deleteIngredientRegistry('$_scope/$_key');
}
