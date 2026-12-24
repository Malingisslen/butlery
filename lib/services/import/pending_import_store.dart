import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/input_detector.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';

/// The link import a closed app left behind.
@immutable
sealed class PendingImport {
  const PendingImport();
}

/// The link was still being fetched.
final class PendingRunning extends PendingImport {
  const PendingRunning(this.url, this.restarts);

  /// Always http or https.
  final String url;

  /// How many times the fetch has been started again after the first.
  final int restarts;
}

/// The recipe was read and waits for its review.
final class PendingReady extends PendingImport {
  const PendingReady(this.recipe, this.relatedNames);

  final Recipe recipe;
  final List<String> relatedNames;
}

/// The one link import under way (BUT-2484), so it survives a closed app.
///
/// Device only and keyed by the account. An automatic sign-out keeps the entry
/// for its owner, as it keeps drafts (PQ-12 = A); an explicit one and an
/// account deletion clear it. An entry another account left behind is deleted
/// unread when the next account reads its own.
///
/// A save under way when the account changes is dropped. One that starts after
/// the change is saved to the new account, so whoever runs the import cancels
/// it at sign-out. Never throws, and never logs the link or the recipe.
class PendingImportStore {
  PendingImportStore({
    String? Function()? currentUserId,
    Future<SharedPreferences> Function()? preferences,
  }) : _currentUserId =
           currentUserId ?? (() => AutoSaveManager.defaultOwnerIdProvider()),
       _preferences = preferences ?? SharedPreferences.getInstance;

  static const String keyPrefix = 'pending_import_v1_';

  static const int maxUrlLength = 2048;

  static const String _urlField = 'url';
  static const String _restartsField = 'restarts';
  static const String _recipeField = 'recipe';
  static const String _relatedNamesField = 'relatedNames';

  final String? Function() _currentUserId;
  final Future<SharedPreferences> Function() _preferences;

  static String _key(String userId) => '$keyPrefix$userId';

  /// The signed-in account's import; null when there is none or nobody is
  /// signed in. An entry that cannot be read is deleted.
  Future<PendingImport?> load() async {
    try {
      final prefs = await _preferences();
      final userId = _signedIn();
      if (userId == null) return null;
      await _dropOtherAccounts(prefs, userId);
      if (_signedIn() != userId) return null;
      final raw = prefs.getString(_key(userId));
      if (raw == null) return null;
      final pending = _decode(raw);
      if (pending == null) await prefs.remove(_key(userId));
      return _signedIn() == userId ? pending : null;
    } catch (e) {
      AppLogger.warning('PendingImportStore: read failed (${e.runtimeType})');
      return null;
    }
  }

  /// Replaces whatever the account had. A link without its scheme gets https,
  /// as the import gives it; anything that is not a web link is not saved.
  Future<void> saveRunning(String url, {int restarts = 0}) async {
    final link = _webLink(url);
    if (link == null) return;
    await _save(() => {_urlField: link, _restartsField: restarts});
  }

  /// Replaces whatever the account had. False when it was not kept.
  Future<bool> saveReady(Recipe recipe, List<String> relatedNames) => _save(
    // The device's own form: `toJson` leaves out the page text and the origin.
    () => {
      _recipeField: recipe.toDeviceJson(),
      _relatedNamesField: relatedNames,
    },
  );

  /// Forgets the signed-in account's import.
  Future<void> clear() async {
    try {
      final userId = _signedIn();
      if (userId == null) return;
      final prefs = await _preferences();
      await prefs.remove(_key(userId));
    } catch (e) {
      AppLogger.warning('PendingImportStore: clear failed (${e.runtimeType})');
    }
  }

  /// Every account's import on this device.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final doomed = prefs
          .getKeys()
          .where((k) => k.startsWith(keyPrefix))
          .toList();
      await Future.wait(doomed.map(prefs.remove));
    } catch (e) {
      AppLogger.warning('PendingImportStore: clear failed (${e.runtimeType})');
    }
  }

  String? _signedIn() {
    final userId = _currentUserId();
    return userId == null || userId.isEmpty ? null : userId;
  }

  Future<bool> _save(Map<String, dynamic> Function() entry) async {
    try {
      final userId = _signedIn();
      if (userId == null) return false;
      final raw = jsonEncode(entry());
      final prefs = await _preferences();
      if (_signedIn() != userId) return false;
      return await prefs.setString(_key(userId), raw);
    } catch (e) {
      AppLogger.warning('PendingImportStore: save failed (${e.runtimeType})');
      return false;
    }
  }

  static PendingImport? _decode(String raw) {
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final recipe = json[_recipeField];
      if (recipe is Map<String, dynamic>) {
        final names = json[_relatedNamesField];
        return PendingReady(
          Recipe.fromDeviceJson(recipe),
          List.unmodifiable(
            names is List ? names.whereType<String>() : const <String>[],
          ),
        );
      }
      final url = json[_urlField];
      final link = url is String ? _webLink(url) : null;
      if (link == null) return null;
      final restarts = json[_restartsField];
      return PendingRunning(link, restarts is int ? restarts : 0);
    } catch (e) {
      // The message of a parse error quotes what it could not read.
      AppLogger.warning('PendingImportStore: unreadable (${e.runtimeType})');
      return null;
    }
  }

  static String? _webLink(String input) {
    final trimmed = input.trim();
    if (trimmed.length > maxUrlLength || trimmed.contains(RegExp(r'\s'))) {
      return null;
    }
    final uri = Uri.tryParse(
      InputDetector.looksLikeDomain(trimmed) ? 'https://$trimmed' : trimmed,
    );
    if (uri == null || uri.host.isEmpty) return null;
    if (!uri.isScheme('http') && !uri.isScheme('https')) return null;
    return uri.toString();
  }

  Future<void> _dropOtherAccounts(
    SharedPreferences prefs,
    String userId,
  ) async {
    final others = prefs
        .getKeys()
        .where((k) => k.startsWith(keyPrefix) && k != _key(userId))
        .toList();
    await Future.wait(others.map(prefs.remove));
  }
}
