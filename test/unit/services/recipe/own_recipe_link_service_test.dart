/// BUT-681: turning the user's own recipe link on and off.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe/own_recipe_link.dart';
import 'package:butlery/repositories/interfaces/recipe_link_repository.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_links_gate.dart';
import 'package:butlery/services/recipe/own_recipe_link_service.dart';

import '../../../infrastructure/factories/linked_recipe_answer.dart';
import '../../../test_support/base_unit_test.dart';

class _Links extends Mock implements RecipeLinkRepository {}

class _Flags extends Mock implements FeatureFlagService {}

Matcher _failsWith(OwnRecipeLinkFailure failure) => throwsA(
  isA<OwnRecipeLinkException>().having((e) => e.failure, 'failure', failure),
);

void main() {
  late _Links links;
  late bool online;
  late bool flagOn;
  late OwnRecipeLinkService service;
  const opened = OpenedRecipeLink(
    code: linkedRecipeCode,
    url: 'https://butlery.se/r/$linkedRecipeCode',
  );

  setUpAll(() async => BaseUnitTest.setupUnit());

  setUp(() {
    links = _Links();
    online = true;
    flagOn = true;
    final flags = _Flags();
    when(
      () => flags.isEnabled(FeatureFlags.enableRecipeLinks),
    ).thenAnswer((_) => flagOn);
    when(
      () => links.createRecipeLink(
        any(),
        reopenCode: any(named: 'reopenCode'),
      ),
    ).thenAnswer((_) async => opened);
    when(() => links.closeRecipeLink(any())).thenAnswer((_) async => true);
    service = OwnRecipeLinkService(
      repository: links,
      gate: RecipeLinksGate(featureFlags: () => flags, complete: true),
      isOnline: () => online,
      readBudget: const Duration(milliseconds: 20),
    );
  });

  test('Ångra passes the closed code on', () async {
    expect(
      await service.open('my-stew', reopenCode: linkedRecipeCode),
      same(opened),
    );
    verify(
      () => links.createRecipeLink('my-stew', reopenCode: linkedRecipeCode),
    );
  });

  test('with the gate off nothing opens, but a link can be closed', () async {
    flagOn = false;

    await expectLater(
      service.open('my-stew'),
      _failsWith(OwnRecipeLinkFailure.linksOff),
    );
    verifyNever(
      () => links.createRecipeLink(
        any(),
        reopenCode: any(named: 'reopenCode'),
      ),
    );
    expect(await service.close('my-stew'), isTrue);
  });

  test('a slow read is offline, never "no link"', () async {
    when(
      () => links.readOwnLink(any()),
    ).thenAnswer((_) => Completer<OwnRecipeLink?>().future);

    await expectLater(
      service.read('my-stew'),
      _failsWith(OwnRecipeLinkFailure.offline),
    );
  });

  test('an unexplained failure with no connection is offline', () async {
    void fails(Object error) =>
        when(() => links.closeRecipeLink(any())).thenThrow(error);
    Future<void> expectFailure(OwnRecipeLinkFailure failure) =>
        expectLater(service.close('my-stew'), _failsWith(failure));

    const other = OwnRecipeLinkException(OwnRecipeLinkFailure.other);
    fails(other);
    await expectFailure(OwnRecipeLinkFailure.other);
    fails(StateError('x'));
    await expectFailure(OwnRecipeLinkFailure.other);

    online = false;
    await expectFailure(OwnRecipeLinkFailure.offline);
    fails(other);
    await expectFailure(OwnRecipeLinkFailure.offline);

    fails(const OwnRecipeLinkException(OwnRecipeLinkFailure.rateLimited));
    await expectFailure(OwnRecipeLinkFailure.rateLimited);
  });
}
