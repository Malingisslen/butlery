// lib/viewmodels/hem/hem_pantry_read.dart
//
// The pantry as Hem reads it: for the "allt i skafferiet" line and for the
// expiry ranking of row 3's suggestion (HemViewModel).
library;

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/ingredients/product_marks.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';

/// Callers that ask while a read is under way share it, so the pantry line
/// and the ranking of one suggestion cost one pantry read. A later call
/// reads again.
class HemPantryRead {
  HemPantryRead(this._read);

  /// The signed-in user's pantry (as the pantry view reads it), or nothing
  /// when nobody is signed in.
  factory HemPantryRead.fromServices() => HemPantryRead(() async {
    final userId = ServiceLocator.get<PermissionService>().currentUserId;
    if (userId == null) return const <PantryItem>[];
    return ServiceLocator.get<PantryService>().getAll(userId);
  });

  final Future<List<PantryItem>> Function() _read;
  Future<List<PantryItem>>? _inFlight;

  Future<List<PantryItem>> items() =>
      _inFlight ??= _read().whenComplete(() => _inFlight = null);

  /// "mjölk (laktosfri)" can be stored with the ordinary milk's id, so such a
  /// row covers nothing here.
  Future<Set<String>> ingredientIds() async => {
    for (final item in await items())
      if (!ProductMarks.any(item.ingredientName)) ?item.ingredientId,
  };

  Future<Map<String, int>> expiringSoon() async =>
      hemExpiringSoon(await items());
}
