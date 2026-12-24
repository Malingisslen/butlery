import 'package:flutter/foundation.dart';
import 'package:butlery/services/import/waiting_links_store.dart';

/// The import box's "Väntar" list, and which link the box fetches by itself
/// (BUT-2484).
class WaitingList extends ChangeNotifier {
  WaitingList({WaitingLinksStore? store})
    : _store = store ?? WaitingLinksStore() {
    WaitingLinksStore.changes.addListener(reload);
  }

  final WaitingLinksStore _store;

  /// A link is tried by itself once while the box is open, so a page that
  /// keeps failing does not cost another import.
  final _tried = <String>{};

  List<WaitingLink> _links = const [];
  bool _disposed = false;

  List<WaitingLink> get links => _links;

  Future<void> reload() async {
    final loaded = await _store.load();
    if (_disposed || listEquals(loaded, _links)) return;
    _links = loaded;
    notifyListeners();
  }

  /// The oldest link not yet tried or held, read again so that it is this
  /// account's.
  Future<String?> next() async {
    await reload();
    for (final link in _links) {
      if (!link.held && _tried.add(link.url)) return link.url;
    }
    return null;
  }

  /// Keeps [link] from being fetched by itself; it stays in the list.
  void skip(String link) => _tried.add(link);

  Future<void> remove(String link) => _store.remove(link);

  @override
  void dispose() {
    _disposed = true;
    WaitingLinksStore.changes.removeListener(reload);
    super.dispose();
  }
}
