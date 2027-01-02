/// "Allt är sparat" may only follow an answer from Firestore that covers the
/// latest write; a question without an answer is asked once, not piled up
/// (BUT-2854).
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/offline/sync_queue_source.dart';
import 'package:butlery/services/offline/unsent_writes.dart';

class _MockAuth extends Mock implements AuthRepository {}

class _Signal extends ChangeNotifier {
  void fire() => notifyListeners();
  bool get watched => hasListeners;
}

/// Firestore's side: each question is a completer the test answers.
class _Firestore {
  final List<Completer<void>> questions = [];
  int get open => questions.where((q) => !q.isCompleted).length;

  Future<void> wait() {
    final q = Completer<void>();
    questions.add(q);
    return q.future;
  }

  void answer() => questions.last.complete();
  void refuse() => questions.last.completeError(StateError('user changed'));
}

const _patience = Duration(seconds: 1);
const _interval = Duration(seconds: 15);

void main() {
  late _Firestore firestore;
  late UnsentWritesProbe probe;
  late _Signal connectivity;
  late StreamController<Object?> queue;

  setUp(() {
    firestore = _Firestore();
    probe = UnsentWritesProbe(
      firestore.wait,
      patience: _patience,
      interval: _interval,
    );
    connectivity = _Signal();
    queue = StreamController<Object?>.broadcast();
  });

  ({List<Object> heard, StreamSubscription<UnsentWrites> sub}) listen() {
    final heard = <Object>[];
    return (
      heard: heard,
      sub: probe
          .watch(connectivity: connectivity, queueChanges: queue.stream)
          .listen(heard.add, onError: (Object _) => heard.add('error')),
    );
  }

  test('nothing is claimed before the answer, and a prompt answer settles', () {
    fakeAsync((async) {
      final w = listen();
      async.flushMicrotasks();
      expect(w.heard, [UnsentWrites.unknown]);

      firestore.answer();
      async.flushMicrotasks();
      expect(w.heard, [UnsentWrites.unknown, UnsentWrites.settled]);
      unawaited(w.sub.cancel());
    });
  });

  test('no answer within the patience means writes wait; one question stands '
      'however long it takes and whatever happens meanwhile', () {
    fakeAsync((async) {
      final w = listen();
      async.elapse(_patience);
      expect(w.heard.last, UnsentWrites.pending);

      connectivity.fire();
      queue.add(null);
      async.elapse(_interval * 20);
      expect(firestore.questions, hasLength(1));
      expect(w.heard, [UnsentWrites.unknown, UnsentWrites.pending]);
      unawaited(w.sub.cancel());
    });
  });

  test('a late answer is confirmed by a new question, since writes made '
      'meanwhile are not in it', () {
    fakeAsync((async) {
      final w = listen();
      async.elapse(_patience);
      firestore.answer();
      async.flushMicrotasks();
      expect(w.heard.last, UnsentWrites.pending);
      expect(firestore.questions, hasLength(2));

      firestore.answer();
      async.flushMicrotasks();
      expect(w.heard.last, UnsentWrites.settled);
      expect(firestore.questions, hasLength(2));
      unawaited(w.sub.cancel());
    });
  });

  test('a write made after "settled" is found by the interval, the '
      'connection and the app queue', () {
    for (final trigger in <void Function(FakeAsync)>[
      (async) => async.elapse(_interval),
      (_) => connectivity.fire(),
      (_) => queue.add(null),
    ]) {
      fakeAsync((async) {
        final w = listen();
        async.flushMicrotasks();
        firestore.answer();
        async.flushMicrotasks();
        final before = firestore.questions.length;

        trigger(async);
        async.flushMicrotasks();
        expect(firestore.questions, hasLength(before + 1));
        async.elapse(_patience);
        expect(w.heard.last, UnsentWrites.pending);
        firestore.answer();
        unawaited(w.sub.cancel());
        async.flushMicrotasks();
      });
    }
  });

  test(
    'a sign of a change while a question stands makes its answer too old',
    () {
      fakeAsync((async) {
        final w = listen();
        async.flushMicrotasks();
        queue.add(null);
        async.flushMicrotasks();
        firestore.answer();
        async.flushMicrotasks();

        expect(w.heard, [UnsentWrites.unknown]);
        expect(firestore.questions, hasLength(2));
        firestore.answer();
        async.flushMicrotasks();
        expect(w.heard.last, UnsentWrites.settled);
        unawaited(w.sub.cancel());
      });
    },
  );

  test('an error takes back "settled", is not asked again at once, and the '
      'next question can settle', () {
    fakeAsync((async) {
      final w = listen();
      async.flushMicrotasks();
      firestore.answer();
      async.flushMicrotasks();

      connectivity.fire();
      async.flushMicrotasks();
      firestore.refuse();
      async.flushMicrotasks();
      expect(w.heard.skip(1), [
        UnsentWrites.settled,
        UnsentWrites.unknown,
        'error',
      ]);
      expect(firestore.questions, hasLength(2));

      async.elapse(_interval);
      expect(firestore.questions, hasLength(3));
      firestore.answer();
      async.flushMicrotasks();
      expect(w.heard.last, UnsentWrites.settled);
      unawaited(w.sub.cancel());
    });
  });

  test('a question that throws at once is an error, not "settled"', () {
    fakeAsync((async) {
      final heard = <Object>[];
      final sub = UnsentWritesProbe(
        () => throw StateError('no Firestore'),
      ).watch().listen(heard.add, onError: (Object _) => heard.add('error'));
      async.flushMicrotasks();
      expect(heard, [UnsentWrites.unknown, 'error']);
      unawaited(sub.cancel());
    });
  });

  test('closing stops the asking, and opening again reuses the question still '
      'without an answer', () {
    fakeAsync((async) {
      final first = listen();
      async.elapse(_patience);
      unawaited(first.sub.cancel());
      async.flushMicrotasks();
      expect(connectivity.watched, isFalse);
      expect(queue.hasListener, isFalse);
      expect(async.pendingTimers, isEmpty);

      final second = listen();
      async.elapse(_patience);
      expect(firestore.questions, hasLength(1));
      expect(second.heard.last, UnsentWrites.pending);

      // The old question says nothing of what was written since.
      firestore.answer();
      async.flushMicrotasks();
      expect(second.heard.last, UnsentWrites.pending);
      expect(firestore.questions, hasLength(2));
      firestore.answer();
      async.flushMicrotasks();
      expect(second.heard.last, UnsentWrites.settled);
      expect(firestore.open, 0);
      expect(first.heard, [UnsentWrites.unknown, UnsentWrites.pending]);
      unawaited(second.sub.cancel());
    });
  });

  group('the app\'s source', () {
    late _MockAuth auth;
    setUp(() => auth = _MockAuth());

    OfflineSyncQueueSource source({UnsentWritesProbe? unsentWrites}) =>
        OfflineSyncQueueSource(
          offlineService: () => null,
          authRepository: () => auth,
          messaging: () => throw StateError('not used'),
          unsentWrites: unsentWrites,
        );

    test('asks for the signed-in user, also without an offline store', () {
      when(() => auth.currentUserId).thenReturn('u1');
      fakeAsync((async) {
        final heard = <UnsentWrites>[];
        final sub = source(
          unsentWrites: probe,
        ).watchUnsentWrites().listen(heard.add);
        async.elapse(_patience);
        expect(heard, [UnsentWrites.unknown, UnsentWrites.pending]);
        unawaited(sub.cancel());
      });
    });

    test('unwired is an error, never "settled"', () async {
      when(() => auth.currentUserId).thenReturn('u1');
      await expectLater(source().watchUnsentWrites(), emitsError(isStateError));
      await expectLater(
        const OfflineSyncQueueSource.unwired().watchUnsentWrites(),
        emitsError(isStateError),
      );
    });

    test('nobody signed in has nothing waiting, and is not asked', () async {
      when(() => auth.currentUserId).thenReturn(null);
      expect(
        await source(unsentWrites: probe).watchUnsentWrites().first,
        UnsentWrites.settled,
      );
      expect(firestore.questions, isEmpty);
    });
  });
}
