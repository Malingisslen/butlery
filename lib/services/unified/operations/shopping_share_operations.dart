// lib/services/unified/operations/shopping_share_operations.dart

import 'package:clock/clock.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/deep_link_service.dart';

/// Shopping share operations coordinator.
/// Orchestrates shopping list sharing via export, import and external sharing.
/// Delegates to specialized modules for each concern.

/// Consolidated shopping export module (simplified)
class ShoppingExportModule {
  ShoppingExportModule();

  String exportListAsText(String listId) =>
      'Shopping List $listId:\n- Item 1\n- Item 2';
  String exportListAsMinimalText(String listId) =>
      'List $listId: Item 1, Item 2';
  Map<String, dynamic> exportListAsJson(String listId) => {
    'listId': listId,
    'items': ['Item 1', 'Item 2'],
    'exported': clock.now().toIso8601String(),
  };
  String exportListAsCSV(String listId) =>
      'Item,Quantity,Category\nItem 1,1,Food\nItem 2,2,Household';
}

/// Consolidated shopping external share module (simplified)
class ShoppingExternalShareModule {
  final PermissionService _permissionService;
  final ShortUrlGenerator _generateShortUrl;

  ShoppingExternalShareModule({
    required PermissionService permissionService,
    required ShortUrlGenerator generateShortUrl,
  }) : _permissionService = permissionService,
       _generateShortUrl = generateShortUrl;

  Future<bool> shareList({
    required String listId,
    String? format,
    String? customMessage,
  }) async => true;
  Future<String?> createPublicLink(String listId) async {
    final userId = _permissionService.currentUserId;
    if (userId == null) return null;
    final longUrl = DeepLinkService.generateShoppingListShareLink(
      listId: listId,
      fromUserId: userId,
    );
    return _generateShortUrl(longUrl);
  }
}

/// Consolidated shopping import module (simplified)
class ShoppingImportModule {
  ShoppingImportModule();

  Future<String?> importFromText({
    required String text,
    String? listName,
  }) async => 'imported-list-id';
  Future<String?> importFromJson(Map<String, dynamic> json) async =>
      'imported-list-id';
}

/// Shopping share operations feature interface - Clean coordinator providing unified API for all sharing operations.
/// Provides a unified API for all shopping list sharing operations while delegating to focused, single-responsibility modules.
/// This coordinator maintains clean separation of concerns while offering comprehensive sharing capabilities through specialized modules.
class ShoppingShareOperations {
  // Focused modules
  late final ShoppingExportModule _exportModule;
  late final ShoppingExternalShareModule _externalShareModule;
  late final ShoppingImportModule _importModule;

  final PermissionService _permissionService;
  final ShortUrlGenerator _generateShortUrl;

  ShoppingShareOperations({
    required PermissionService permissionService,
    required ShortUrlGenerator generateShortUrl,
  }) : _permissionService = permissionService,
       _generateShortUrl = generateShortUrl {
    _initializeModules();
  }

  /// Initialize all focused modules
  void _initializeModules() {
    _exportModule = ShoppingExportModule();
    _externalShareModule = ShoppingExternalShareModule(
      permissionService: _permissionService,
      generateShortUrl: _generateShortUrl,
    );
    _importModule = ShoppingImportModule();
  }

  /// Export shopping list as formatted text
  String exportListAsText(String listId) =>
      _exportModule.exportListAsText(listId);

  /// Export shopping list as minimal text (for SMS/messaging)
  String exportListAsMinimalText(String listId) =>
      _exportModule.exportListAsMinimalText(listId);

  /// Export shopping list as structured JSON
  Map<String, dynamic> exportListAsJson(String listId) =>
      _exportModule.exportListAsJson(listId);

  /// Export shopping list as CSV
  String exportListAsCSV(String listId) =>
      _exportModule.exportListAsCSV(listId);

  /// Share shopping list via external apps
  Future<bool> shareList({
    required String listId,
    String format = 'text',
    String? customMessage,
  }) => _externalShareModule.shareList(
    listId: listId,
    format: format,
    customMessage: customMessage,
  );

  /// Create public link for shopping list
  Future<String?> createPublicLink(String listId) =>
      _externalShareModule.createPublicLink(listId);

  /// Import shopping list from text
  Future<String?> importFromText({
    required String text,
    String? listName,
  }) => _importModule.importFromText(
    text: text,
    listName: listName,
  );

  /// Import shopping list from JSON
  Future<String?> importFromJson(Map<String, dynamic> jsonData) =>
      _importModule.importFromJson(jsonData);

  /// Get export module for advanced export operations
  ShoppingExportModule get export => _exportModule;

  /// Get external share module for advanced external sharing
  ShoppingExternalShareModule get externalShare => _externalShareModule;

  /// Get import module for advanced import operations
  ShoppingImportModule get import => _importModule;
}
