// lib/viewmodels/hem/hem_week_saves.dart

import 'dart:async';

/// Reads Hem's week again after it was saved elsewhere in the app (Meny, a
/// recipe page), gathering the saves of a moment into one read.
class HemWeekSaves {
  HemWeekSaves(Stream<void>? saved, void Function() reread) {
    _saved = saved?.listen((_) {
      _timer?.cancel();
      _timer = Timer(settle, reread);
    });
  }

  static const Duration settle = Duration(seconds: 1);

  StreamSubscription<void>? _saved;
  Timer? _timer;

  void dispose() {
    unawaited(_saved?.cancel());
    _timer?.cancel();
  }
}
