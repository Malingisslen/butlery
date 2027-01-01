// Malin's decision (megagenomgången): the primary button's colour follows the
// place. Saffron (HeroButton) opens a flow: Hem, sign-in, start cooking. Dark
// green (FormButton) is the button on forms and account
// pages. A file outside the flow starts cannot draw a saffron
// button.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _flowStarts = <String>{
  'lib/widgets/common/state/hem_empty_state.dart',
  'lib/views/hem/hem_tonight_card.dart',
  // "Stämmer" on Hem's week review card: Hem is a flow start (Malin's approved
  // startskärmen mockup, 7 Dec).
  'lib/views/hem/week_review_card.dart',
  'lib/views/auth_view.dart',
  'lib/views/auth/guest_start_view.dart',
  'lib/views/auth/mfa_challenge_view.dart',
  'lib/views/recipe_detail/recipe_detail_hero_buttons.dart',
  'lib/views/recipe_detail/recipe_action_bar.dart',
  'lib/views/recipe_detail_view.dart',
  // Föreslå veckomeny / Fyll i resten av veckan start the week's planning flow.
  'lib/widgets/menu/veckomeny_selection_widgets.dart',
  'lib/widgets/common/buttons/hero_button.dart',
};

// Friend-request and friend-profile buttons that the sketch draws in saffron
// under B-75 (Acceptera on every request row) and B-76 (one saffron action on
// the friend profile). B-169 keeps them saffron as drawn; the pins keep the
// list from growing.
const _friendButtons = <String, int>{
  'lib/views/social/friend_requests/friend_request_card.dart': 1,
  'lib/views/social/friend_requests/friend_requests_view.dart': 1,
  'lib/widgets/social/public_profile_friend_button.dart': 2,
};

// The Inköp add button and its empty-state button stay saffron: a list is
// neither a form nor an account page, so Malin exempted them from B-158
// (2026-10-28, .claude/rules/design-system.md "Primary button colour by place").
const _shoppingButtons = <String, int>{
  'lib/views/unified_shopping/widgets/shopping_app_bar.dart': 1,
  'lib/views/unified_shopping/widgets/shopping_list_content.dart': 1,
};

// "Välj skärmbild" on the page that helps a YouTube import along: drawn in
// saffron in the mockup Malin approved (BUT-2609, 22 Dec 2026).
const _importButtons = <String, int>{
  'lib/widgets/import/youtube_import_outcomes.dart': 1,
};

String _code(String path) => File(path)
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
    .replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

final _hero = RegExp(r'\bHeroButton\s*\(');

Map<String, int> _heroOutsideFlowStarts() {
  final counts = <String, int>{};
  for (final root in ['lib/views', 'lib/widgets']) {
    for (final file in Directory(root).listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      if (_flowStarts.contains(path)) continue;
      final n = _hero.allMatches(_code(path)).length;
      if (n > 0) counts[path] = n;
    }
  }
  return counts;
}

void main() {
  test('the saffron button is drawn only where a flow starts', () {
    for (final path in _flowStarts) {
      expect(
        File(path).existsSync(),
        isTrue,
        reason: '$path moved; update the list',
      );
    }
    expect(_heroOutsideFlowStarts(), {
      // Only the two recovery actions and the two dark cooking controls
      // moved out of their flow-start files (BUT-2806).
      'lib/views/auth/mfa_recovery_support.dart': 2,
      'lib/views/cooking_instructions_panel.dart': 2,
      ..._friendButtons,
      ..._shoppingButtons,
      ..._importButtons,
    });
  });

  test('sign-in is the only saffron button in auth_view; Skapa konto is dark '
      'green', () {
    final code = _code('lib/views/auth_view.dart');
    expect(_hero.allMatches(code).length, 1);
    expect(RegExp(r'\bFormButton\s*\(').allMatches(code).length, 1);
    expect(
      RegExp(
        r'isLoginMode\)\s*HeroButton\([\s\S]*?authLogin[\s\S]*?else\s*FormButton\([\s\S]*?authCreateAccount',
      ).hasMatch(code),
      isTrue,
    );
  });
}
