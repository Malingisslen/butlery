import 'dart:async';

import 'package:butlery/core/utils/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Takes away what web pages opened inside the app left on the phone.
///
/// Android keeps one store of cookies and page data for the whole app, shared
/// by the page the user looks at and the hidden one an import reads. So the
/// store is never emptied while an import reads: the emptying then waits until
/// the last reader is done.
class WebPageData {
  const WebPageData._();

  static int _readers = 0;
  static bool _waiting = false;
  static Future<void> _last = Future.value();

  /// Replaces the emptying itself in tests, where no browser exists.
  @visibleForTesting
  static Future<void> Function()? clearOverride;

  /// A future from an earlier test never answers in the next one's zone.
  @visibleForTesting
  static void reset() {
    _readers = 0;
    _waiting = false;
    _last = Future.value();
    clearOverride = null;
  }

  /// Marks that a hidden page is being read. The returned function ends it and
  /// may be called more than once.
  static VoidCallback hold() {
    _readers++;
    var released = false;
    return () {
      if (released) return;
      released = true;
      _readers--;
      if (_readers == 0 && _waiting) unawaited(clear());
    };
  }

  /// Completes at once when an import is reading: the store is then emptied
  /// when it is done. Never throws.
  static Future<void> clear() {
    if (_readers > 0) {
      _waiting = true;
      return Future.value();
    }
    _waiting = false;
    return _last = _last.then((_) => (clearOverride ?? _empty)());
  }

  /// For a page that is closing: its browser is taken down after this frame,
  /// and writes until then.
  static void clearWhenClosed() {
    unawaited(Future<void>.delayed(const Duration(seconds: 1), clear));
  }

  static Future<void> _empty() async {
    if (kIsWeb) return;
    final android = defaultTargetPlatform == TargetPlatform.android;
    if (!android && defaultTargetPlatform != TargetPlatform.iOS) return;
    await _try('cookies', () => CookieManager.instance().deleteAllCookies());
    await _try('cache', InAppWebViewController.clearAllCache);
    await _try('page data', () {
      final storage = WebStorageManager.instance();
      return android
          ? storage.deleteAllData()
          : storage.removeDataModifiedSince(
              dataTypes: WebsiteDataType.ALL,
              date: DateTime.fromMillisecondsSinceEpoch(0),
            );
    });
  }

  /// One step that fails must not keep the others from running. A plugin
  /// method missing on a platform throws an [Error], so all is caught.
  static Future<void> _try(String what, Future<Object?> Function() step) async {
    try {
      await step().timeout(const Duration(seconds: 5));
    } catch (e) {
      AppLogger.warning('Could not clear web $what: ${e.runtimeType}');
    }
  }
}
