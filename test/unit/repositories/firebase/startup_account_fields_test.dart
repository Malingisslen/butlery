import 'package:butlery/repositories/firebase/startup_account_fields.dart';
import 'package:clock/clock.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final signIn = DateTime.utc(2026, 12, 30);
  late FakeFirebaseFirestore db;
  late int reads;
  setUp(() {
    db = FakeFirebaseFirestore();
    reads = 0;
  });
  Future<Map<String, dynamic>> read(
    AccountReader caller, {
    String uid = 'u',
    int session = 0,
    bool fail = false,
  }) => StartupAccountFields.read(
    firestore: db,
    userId: uid,
    lastSignIn: signIn.add(Duration(minutes: session)),
    reader: caller,
    load: () async {
      reads++;
      if (fail) throw StateError('offline');
      return {
        'sessionsRevokedAt': session,
        'lastWinBackVariant': uid,
        'privateData': 'ignored',
      };
    },
  );
  const a = AccountReader.signOutNotice, b = AccountReader.winback;
  test('one startup read in either order, only the selected fields', () async {
    for (final pair in [(a, b), (b, a)]) {
      final before = reads;
      final results = await Future.wait([read(pair.$1), read(pair.$2)]);
      expect(reads, before + 1);
      expect(results.first, {
        'sessionsRevokedAt': 0,
        'lastWinBackVariant': 'u',
      });
      expect(results.last, results.first);
    }
  });
  test('user, sign-in or repeated request forces a fresh read', () async {
    await read(a);
    expect((await read(b, uid: 'next'))['lastWinBackVariant'], 'next');
    await read(a, uid: 'next', session: 1);
    await read(a, uid: 'next', session: 1);
    expect(reads, 4);
  });
  test('expired or failed reads are not reused', () async {
    await withClock(Clock.fixed(signIn), () => read(b));
    await withClock(
      Clock.fixed(signIn.add(const Duration(seconds: 21))),
      () => read(a),
    );
    expect(reads, 2);
    await expectLater(read(a, fail: true), throwsStateError);
    await read(b);
    expect(reads, 4);
  });
}
