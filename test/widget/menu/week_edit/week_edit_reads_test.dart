/// V-122: the "Vad vill du ändra?" field's flow adds no Firestore read and
/// no LLM call. The one read it may cause is the lexicon, which MenuService
/// loads once per session and shares with the wish field.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

import '../../../test_support/base_unit_test.dart';
import '../household_week_harness.dart';
import 'week_edit_harness.dart';

class _CountingLexicon implements LexiconProvider {
  int loads = 0;

  @override
  Future<Lexicon> load() {
    loads++;
    return const CodeLexiconProvider().load();
  }
}

class _SpyLlm extends Mock implements LlmService {}

void main() {
  late _SpyLlm llm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    weRegisterFallbacks();
  });

  setUp(() async {
    await weSetUpVoice();
    llm = _SpyLlm();
    GetIt.instance.registerSingleton<LlmService>(llm);
  });
  tearDown(weTearDownVoice);

  final nutty = weRecipe('Lasagne', allergens: {'nötter': TriState.contains});
  final pasta = weRecipe(
    'Laxpasta',
    tags: {'pasta-dish'},
    allergens: {'nötter': TriState.free},
  );
  final soup = weRecipe('Soppa', allergens: {'nötter': TriState.free});
  final library = [nutty, pasta, soup];
  final week = hhWeek([
    weDish(DayOfWeek.tue, 'Lasagne'),
    weDish(DayOfWeek.fri, 'Soppa'),
  ], household: null);

  testWidgets('four different sentences read the week from memory: no week '
      'read, no LLM call, and the lexicon is loaded once', (tester) async {
    await withClock(Clock.fixed(hhNow), () async {
      final provider = _CountingLexicon();
      final menu = MenuService(lexiconProvider: provider);
      final rig = await pumpWeekEdit(
        tester,
        week,
        library: library,
        scope: MealAllergenScope(household: UserAllergenPreferences.none),
        loadLexicon: menu.loadLexicon,
      );
      clearInteractions(rig.service);

      await weSend(tester, 'byt tisdag till pasta');
      expect(find.textContaining('Byter Tisdag: Lasagne →'), findsOneWidget);
      await weSend(tester, 'ta bort fredag');
      expect(find.text('Tar bort Fredag: Soppa'), findsOneWidget);
      await weSend(tester, 'vi blir 6 på lördag');
      expect(find.text('Lördag middag: 6 äter'), findsOneWidget);
      await weSend(tester, 'utan nötter');
      expect(find.textContaining('Byter Tisdag: Lasagne →'), findsOneWidget);

      expect(provider.loads, 1, reason: 'the lexicon is a session cache');
      verifyNever(() => rig.service.readWeek(any()));
      verifyZeroInteractions(llm);
    });
  });
}
