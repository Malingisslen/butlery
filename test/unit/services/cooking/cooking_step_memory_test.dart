import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/cooking/cooking_step_memory.dart';

/// Intention: the step a cook left on survives the app being closed, and
/// Klart or a sign-out forgets it.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CookingStepMemory.reset();
  });

  test(
    'a remembered step is found again after the session memory is lost',
    () async {
      CookingStepMemory.remember('r1', 3);
      // Let the write finish before the "restart".
      await pumpEventQueue();
      await pumpEventQueue();

      CookingStepMemory.reset();
      expect(CookingStepMemory.recall('r1'), 0);
      expect(await CookingStepMemory.load('r1'), 3);
      expect(await CookingStepMemory.load('other'), 0);
    },
  );

  test('Klart clears the step on the device too', () async {
    CookingStepMemory.remember('r1', 2);
    await pumpEventQueue();
    CookingStepMemory.clear('r1');
    await pumpEventQueue();

    CookingStepMemory.reset();
    expect(await CookingStepMemory.load('r1'), 0);
  });

  test('clearAll empties memory and device', () async {
    CookingStepMemory.remember('r1', 2);
    await pumpEventQueue();
    await CookingStepMemory.clearAll();

    CookingStepMemory.reset();
    expect(await CookingStepMemory.load('r1'), 0);
  });

  test(
    'a step cleared before the device copy has loaded is not brought back',
    () async {
      SharedPreferences.setMockInitialValues({
        CookingStepMemory.prefsKey: '{"r1":3,"r2":1}',
      });
      CookingStepMemory.reset();

      CookingStepMemory.clear('r1');
      await pumpEventQueue();

      CookingStepMemory.reset();
      expect(await CookingStepMemory.load('r1'), 0);
      expect(await CookingStepMemory.load('r2'), 1);
    },
  );
}
