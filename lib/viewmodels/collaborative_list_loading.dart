part of 'collaborative_shopping_viewmodel.dart';

extension _CollaborativeListLoading on CollaborativeShoppingViewModel {
  Future<void> _loadList() async {
    try {
      AppLogger.info('📋 Laddar kollaborativ lista: $listId');

      var targetList = _shoppingService.lists.firstWhereOrNull(
        (list) => list.id == listId,
      );

      // If not in memory, try loading from service first
      if (targetList == null) {
        await _shoppingService.loadLists();
        targetList = _shoppingService.lists.firstWhereOrNull(
          (list) => list.id == listId,
        );
      }

      if (targetList != null && !targetList.rowsLoaded) {
        if (!await _shoppingService.loadRows([listId])) {
          throw StateError('Shopping list unavailable');
        }
        targetList = _shoppingService.lists.firstWhereOrNull(
          (l) => l.id == listId && l.rowsLoaded,
        );
      }
      if (targetList != null) {
        _currentList = targetList;
        _updateActivity(AppLocale.current.statusListLoaded, clock.now());
        AppLogger.success('✅ Kollaborativ lista laddad: ${targetList.name}');
      } else {
        AppLogger.error('❌ Kollaborativ lista inte hittad: $listId');
        throw Exception(AppLocale.current.errorListNotFound);
      }
    } catch (e) {
      AppLogger.error('❌ Fel vid laddning av kollaborativ lista', e);
      throw Exception(AppLocale.current.errorUnexpected);
    }
  }
}
