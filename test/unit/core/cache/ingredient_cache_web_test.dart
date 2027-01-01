import 'package:butlery/core/cache/cache_dao_stub.dart';
import 'package:butlery/core/cache/ingredient_cache_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';

void main() {
  test(
    'a startup sweep removes another account but keeps shared foods',
    () async {
      final db = CacheDao(databaseFactory: newDatabaseFactoryMemory());
      addTearDown(db.close);
      final cache = IngredientCache('v1', database: db);
      await db.putJson(
        boxName: 'recipes',
        userId: 'last',
        key: 'r1',
        value: 'private',
      );
      await cache.write('shared foods');
      await db.clearReadCachesExcept('next');
      expect(await db.getJson('recipes', 'last', 'r1'), isNull);
      expect(await cache.read(), 'shared foods');
      await db.clearReadCachesExcept(null);
      expect(await cache.read(), 'shared foods');
    },
  );
  test(
    'the web registry survives reopening and only clears its own data',
    () async {
      final factory = newDatabaseFactoryMemory();
      final db = CacheDao(databaseFactory: factory);
      final first = IngredientCache('v1', database: db, scope: 'test');
      expect(await first.read(), isNull);
      await first.write('first');
      await first.write('changed');
      await db.close();
      final next = CacheDao(databaseFactory: factory);
      addTearDown(next.close);
      final reopened = IngredientCache('v1', database: next, scope: 'test');
      final other = IngredientCache('v1', database: next, scope: 'prod');
      final upgraded = IngredientCache('v2', database: next, scope: 'test');
      expect(await reopened.read(), 'changed');
      expect(await upgraded.read(), isNull);
      expect(await other.read(), isNull);
      await other.write('separate');
      await next.putJson(
        boxName: 'recipes',
        userId: 'owner',
        key: 'v1',
        value: 'private',
      );
      await reopened.clear();
      expect(await reopened.read(), isNull);
      expect(await other.read(), 'separate');
      expect(await next.getJson('recipes', 'owner', 'v1'), 'private');
    },
  );
}
