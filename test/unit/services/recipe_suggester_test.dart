/// BUT-2660: who a suggestion is from, when that person is not a friend, and
/// which typed tags are turned away before anything is sent.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/recipe_suggester.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_suggestion_draft.dart';

import '../../test_support/base_unit_test.dart';
import '../../test_support/invited_recipes.dart';

class _Friends extends Mock implements FriendsReader {}

class _Profiles extends Mock implements ProfileDirectory {}

void main() {
  setUp(() async => BaseUnitTest.setupUnitWithProductionLocator());
  tearDownAll(() async => BaseUnitTest.teardownUnit());

  group('findRecipeSuggester', () {
    late _Friends friends;
    late _Profiles profiles;

    setUp(() {
      friends = _Friends();
      profiles = _Profiles();
      when(() => friends.friendByUid('g')).thenReturn(null);
      when(() => friends.blockedUsers).thenReturn(<String>{});
    });

    Future<RecipeSuggester> find() =>
        findRecipeSuggester('g', friends: friends, profiles: profiles);

    test('someone blocked is not named, and their profile not read', () async {
      when(() => friends.blockedUsers).thenReturn({'g'});

      final found = await find();

      expect((found.name, found.isFriend), ('', false));
      verifyNever(() => profiles.getUserProfile(any()));
    });

    test('a profile that cannot be read leaves the name unknown', () async {
      when(
        () => profiles.getUserProfile('g'),
      ).thenAnswer((_) async => throw StateError('offline'));

      final found = await find();

      expect((found.name, found.isFriend), ('', false));
    });

    test('a profile there is none of leaves the name unknown', () async {
      when(
        () => profiles.getUserProfile('g'),
      ).thenAnswer((_) async => null as UserProfile?);

      expect((await find()).name, '');
    });
  });

  group('a tag typed into a suggestion', () {
    late RecipeSuggestionDraft draft;

    setUp(() {
      final original = invitedRecipe('r1');
      final state = RecipeFormState(initialRecipe: original);
      addTearDown(state.dispose);
      draft = RecipeSuggestionDraft(
        original: original,
        state: state,
        notify: () {},
        storage: () => null,
      );
    });

    test('too short or too long is turned away', () {
      expect(draft.addTag(' a '), SuggestedTagRefusal.tooShort);
      expect(draft.addTag('x' * 41), SuggestedTagRefusal.tooLong);
      expect(draft.tags, isEmpty);
      expect(draft.addTag('x' * 40), isNull);
    });

    test('that is already there is turned away, whatever its case', () {
      expect(draft.addTag('snabbt'), isNull);
      expect(draft.addTag(' Snabbt '), SuggestedTagRefusal.alreadyThere);
    });

    test('past the number the owner reads is turned away', () {
      for (var i = 0; i < 20; i++) {
        expect(draft.addTag('tagg$i'), isNull, reason: '$i');
      }
      expect(draft.addTag('enfortill'), SuggestedTagRefusal.tooMany);
    });

    test('and removed again leaves no change to send', () {
      draft.addTag('snabbt');
      expect(draft.hasChanges, isTrue);

      draft.removeTag('snabbt');

      expect(draft.tags, isEmpty);
      expect(draft.hasChanges, isFalse);
    });
  });
}
