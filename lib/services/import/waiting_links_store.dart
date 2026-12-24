import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/import/input_detector.dart';
import 'package:butlery/services/persistence/auto_save_manager.dart';

/// One link saved to be imported later.
@immutable
class WaitingLink {
  const WaitingLink({
    required this.url,
    required this.savedAt,
    this.held = false,
  });

  /// Always http or https.
  final String url;
  final DateTime savedAt;

  /// The user put it aside: it waits to be opened by hand and is never
  /// fetched by itself.
  final bool held;

  @override
  bool operator ==(Object other) =>
      other is WaitingLink &&
      other.url == url &&
      other.savedAt == savedAt &&
      other.held == held;

  @override
  int get hashCode => Object.hash(url, savedAt, held);
}

/// What [WaitingLinksStore.add] did. Only [added] and [alreadyWaiting] mean
/// the link is kept.
enum WaitingLinkAdd {
  added,
  alreadyWaiting,

  /// [WaitingLinksStore.maxLinks] are waiting. The oldest is not dropped to
  /// make room, since the user was told it is saved.
  full,
  notALink,

  /// Nobody is signed in, or the device refused the write.
  notSaved,
}

/// The links under "Väntar" in the import box (BUT-2484), oldest first.
///
/// Device only and keyed by the account. An automatic sign-out keeps the list
/// for its owner, as it keeps drafts (PQ-12 = A); an explicit one and an
/// account deletion clear it. A list another account left behind is deleted
/// unread when the next account reads its own.
///
/// Nothing is cached here: every call reads the signed-in account after its
/// last wait, so a list read before an account change cannot be written after
/// it. Read [load] again right before a fetch, for the same reason. Never
/// throws, and never logs a link.
class WaitingLinksStore {
  WaitingLinksStore({
    String? Function()? currentUserId,
    Future<SharedPreferences> Function()? preferences,
  }) : _currentUserId =
           currentUserId ?? (() => AutoSaveManager.defaultOwnerIdProvider()),
       _preferences = preferences ?? SharedPreferences.getInstance;

  static const String keyPrefix = 'waiting_import_links_v1_';

  /// Where the one waiting link was kept before there was a list.
  static const String singleLinkKey = 'butlery_pending_import_url';

  static const int maxLinks = 50;
  static const int maxUrlLength = 2048;

  static final ValueNotifier<int> _revision = ValueNotifier(0);

  /// Fires after an [add], [remove] or [clearAll] that changed a list, from
  /// any instance. Shared, because a sign-out clears without an instance.
  static Listenable get changes => _revision;

  final String? Function() _currentUserId;
  final Future<SharedPreferences> Function() _preferences;

  static String _key(String userId) => '$keyPrefix$userId';

  /// The signed-in account's links; empty when nobody is signed in.
  Future<List<WaitingLink>> load() async {
    try {
      final prefs = await _preferences();
      final userId = _signedIn();
      if (userId == null) return const [];
      await _dropOtherAccounts(prefs, userId);
      await _adoptSingleLink(prefs);
      final now = _signedIn();
      return now == null ? const [] : List.unmodifiable(_read(prefs, now));
    } catch (e) {
      AppLogger.warning('WaitingLinksStore: read failed (${e.runtimeType})');
      return const [];
    }
  }

  /// Saves [url] last in the list. A link without its scheme gets https, as
  /// the import gives it. Text around the link makes it [WaitingLinkAdd.notALink].
  /// A link already waiting is held or released as [held] says.
  Future<WaitingLinkAdd> add(String url, {bool held = false}) async {
    final link = _webLink(url);
    if (link == null) return WaitingLinkAdd.notALink;
    try {
      final prefs = await _preferences();
      await _adoptSingleLink(prefs);
      final userId = _signedIn();
      if (userId == null) return WaitingLinkAdd.notSaved;
      final links = _read(prefs, userId);
      final at = links.indexWhere((l) => l.url == link);
      if (at >= 0) {
        if (links[at].held == held) return WaitingLinkAdd.alreadyWaiting;
        links[at] = WaitingLink(
          url: link,
          savedAt: links[at].savedAt,
          held: held,
        );
        if (!await _write(prefs, userId, links)) return WaitingLinkAdd.notSaved;
        _revision.value++;
        return WaitingLinkAdd.alreadyWaiting;
      }
      if (links.length >= maxLinks) return WaitingLinkAdd.full;
      links.add(WaitingLink(url: link, savedAt: clock.now(), held: held));
      if (!await _write(prefs, userId, links)) return WaitingLinkAdd.notSaved;
      _revision.value++;
      return WaitingLinkAdd.added;
    } catch (e) {
      AppLogger.warning('WaitingLinksStore: add failed (${e.runtimeType})');
      return WaitingLinkAdd.notSaved;
    }
  }

  /// Takes [url] off the list; nothing happens when it is not there.
  Future<void> remove(String url) async {
    final link = _webLink(url) ?? url;
    try {
      final prefs = await _preferences();
      await _adoptSingleLink(prefs);
      final userId = _signedIn();
      if (userId == null) return;
      final links = _read(prefs, userId);
      final before = links.length;
      links.removeWhere((l) => l.url == link);
      if (links.length == before) return;
      await _write(prefs, userId, links);
      _revision.value++;
    } catch (e) {
      AppLogger.warning('WaitingLinksStore: remove failed (${e.runtimeType})');
    }
  }

  /// Every account's list on this device, and the single link before it.
  static Future<void> clearAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final doomed = prefs
          .getKeys()
          .where((k) => k.startsWith(keyPrefix) || _singleLinkKeys.contains(k))
          .toList();
      if (doomed.isEmpty) return;
      await Future.wait(doomed.map(prefs.remove));
      _revision.value++;
    } catch (e) {
      AppLogger.warning('WaitingLinksStore: clear failed (${e.runtimeType})');
    }
  }

  static final Set<String> _singleLinkKeys = {
    singleLinkKey,
    AutoSaveManager.ownerKeyFor(singleLinkKey),
  };

  String? _signedIn() {
    final userId = _currentUserId();
    return userId == null || userId.isEmpty ? null : userId;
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

  List<WaitingLink> _read(SharedPreferences prefs, String userId) {
    final links = <WaitingLink>[];
    for (final raw in prefs.getStringList(_key(userId)) ?? const <String>[]) {
      final link = _decode(raw);
      if (link != null && !links.any((l) => l.url == link.url)) links.add(link);
    }
    return links;
  }

  static WaitingLink? _decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final url = json['url'];
      final savedAt = json['savedAt'];
      if (url is! String || savedAt is! int) return null;
      final link = _webLink(url);
      if (link == null) return null;
      return WaitingLink(
        url: link,
        savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt),
        held: json['held'] == true,
      );
    } on FormatException {
      return null;
    }
  }

  Future<bool> _write(
    SharedPreferences prefs,
    String userId,
    List<WaitingLink> links,
  ) {
    if (links.isEmpty) return prefs.remove(_key(userId));
    return prefs.setStringList(_key(userId), [
      for (final link in links)
        jsonEncode({
          'url': link.url,
          'savedAt': link.savedAt.millisecondsSinceEpoch,
          if (link.held) 'held': true,
        }),
    ]);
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

  /// Moves the single link into its owner's list. One that belongs to someone
  /// else, or to nobody, is deleted unread, as `AutoSaveManager` does.
  Future<void> _adoptSingleLink(SharedPreferences prefs) async {
    final userId = _signedIn();
    final single = prefs.getString(singleLinkKey);
    if (userId == null || single == null) return;
    final owner = prefs.getString(AutoSaveManager.ownerKeyFor(singleLinkKey));
    final link = owner == userId ? _webLink(single) : null;
    if (link != null) {
      final links = _read(prefs, userId);
      if (!links.any((l) => l.url == link)) {
        links.insert(0, WaitingLink(url: link, savedAt: clock.now()));
        // Kept under the old key until the new one holds it.
        if (!await _write(prefs, userId, links)) return;
      }
    }
    await Future.wait(_singleLinkKeys.map(prefs.remove));
  }
}
