/// A no to AI reading of links is kept on the device, for that account only.
library;

import 'package:butlery/services/account/ai_reading_no_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a no is remembered for the account that said it', () async {
    SharedPreferences.setMockInitialValues({});
    String? signedIn = 'alice';
    final store = AiReadingNoStore(currentUserId: () => signedIn);
    expect(await store.saidNo(), isFalse);

    await store.saveNo();

    expect(
      await AiReadingNoStore(currentUserId: () => 'alice').saidNo(),
      isTrue,
    );
    signedIn = 'bob';
    expect(await store.saidNo(), isFalse);
    signedIn = null;
    await store.saveNo();
    expect(await store.saidNo(), isFalse);
  });
}
