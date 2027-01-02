/// Whether Firestore still holds writes the server has not answered.
///
/// Shopping lists, the pantry and the weekly menu are written straight to
/// Firestore, whose own queue keeps them without a connection (accepted
/// deviation F3-1), so the app's queue never counts them (BUT-2854).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

enum UnsentWrites {
  /// Firestore has not answered yet, or the question failed.
  unknown,

  /// At least one write has not reached the server.
  pending,

  /// Every write has reached the server.
  settled,
}

/// Asks Firestore whether writes are left, one question at a time.
///
/// The question is answered only when the writes waiting at that moment have
/// been sent, and a timeout does not take it back. One probe is therefore
/// shared by every screen that watches, so screens opened without a
/// connection do not pile up questions.
class UnsentWritesProbe {
  UnsentWritesProbe(
    this._waitForPendingWrites, {
    this.patience = const Duration(seconds: 1),
    this.interval = const Duration(seconds: 15),
  });

  final Future<void> Function() _waitForPendingWrites;

  /// How long an answer may take before writes count as waiting. With nothing
  /// waiting Firestore answers at once, also without a connection.
  final Duration patience;

  /// How often the question is put again while someone watches. It is answered
  /// on the device and reads no documents.
  final Duration interval;

  Future<void>? _question;

  Future<void> _ask() => _question ??= Future.sync(
    _waitForPendingWrites,
  ).whenComplete(() => _question = null);

  /// The state, live. Asked when listened to, when [connectivity] notifies,
  /// when [queueChanges] emits and every [interval]. A failed question gives
  /// [UnsentWrites.unknown] and an error, and is put again at the next of
  /// those moments.
  Stream<UnsentWrites> watch({
    Listenable? connectivity,
    Stream<Object?>? queueChanges,
  }) {
    late final StreamController<UnsentWrites> controller;
    StreamSubscription<Object?>? queue;
    Timer? patienceTimer;
    Timer? intervalTimer;
    UnsentWrites? last;
    var listening = false;
    var asking = false;
    // An answer covers only writes made before its question, so "settled"
    // takes a question asked after the latest sign of a change.
    var askAgain = false;

    void emit(UnsentWrites state) {
      if (!listening || state == last) return;
      last = state;
      controller.add(state);
    }

    Future<void> ask() async {
      if (asking) {
        askAgain = true;
        return;
      }
      asking = true;
      do {
        askAgain = _question != null;
        patienceTimer = Timer(patience, () {
          askAgain = true;
          emit(UnsentWrites.pending);
        });
        try {
          await _ask();
          if (!askAgain) emit(UnsentWrites.settled);
        } catch (e, stack) {
          askAgain = false;
          emit(UnsentWrites.unknown);
          if (listening) controller.addError(e, stack);
        } finally {
          patienceTimer?.cancel();
        }
      } while (askAgain && listening);
      asking = false;
    }

    void onSignal() => unawaited(ask());

    controller = StreamController<UnsentWrites>(
      onListen: () {
        listening = true;
        emit(UnsentWrites.unknown);
        connectivity?.addListener(onSignal);
        queue = queueChanges?.listen(
          (_) => onSignal(),
          // The queue's own reader reports this failure.
          onError: (Object _) {},
        );
        intervalTimer = Timer.periodic(interval, (_) => onSignal());
        onSignal();
      },
      onCancel: () async {
        listening = false;
        patienceTimer?.cancel();
        intervalTimer?.cancel();
        connectivity?.removeListener(onSignal);
        await queue?.cancel();
      },
    );
    return controller.stream;
  }
}
