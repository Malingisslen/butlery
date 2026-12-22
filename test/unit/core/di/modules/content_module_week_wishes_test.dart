/// BUT-2628: every reader asks for WeekWishes with `tryGet`, so without the
/// registration suggestions would quietly stop following the week's wish.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/modules/content_module.dart';
import 'package:butlery/services/menu/week_wishes.dart';

void main() {
  test('the content module registers the week wishes', () async {
    SharedPreferences.setMockInitialValues({});
    final container = GetIt.asNewInstance();
    addTearDown(container.reset);
    await ContentModule().configure(container);

    expect(container.isRegistered<WeekWishes>(), isTrue);
  });
}
