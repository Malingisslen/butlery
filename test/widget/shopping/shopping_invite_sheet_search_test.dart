// BUT-2679: a misspelled search in the invite sheet guesses among the friends
// who can be invited, never among the list's members.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/social_request.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/services/unified/operations/list_invitation_operations.dart';
import 'package:butlery/widgets/shopping/shopping_invite_sheet.dart';

import '../../helpers/user_profile_factory.dart';
import '../../infrastructure/helpers/widget_test_app.dart';

class _NoInvitations extends Fake implements ListInvitationOperations {
  @override
  String? get currentUserId => 'owner';

  @override
  Stream<List<SocialRequest>> pendingSentForList(String listId) =>
      const Stream.empty();
}

void main() {
  testWidgets('a guess never offers someone already on the list', (
    tester,
  ) async {
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ShoppingInviteSheet(
          list: UnifiedShoppingList(
            id: 'list-1',
            name: 'Handla',
            ownerId: 'owner',
            ownerDisplayName: 'Malin',
            type: ListType.collaborative,
            lastActivityAt: DateTime(2026, 9, 1),
            lastActivityByDisplayName: 'Malin',
          ),
          userDisplayNames: const {},
          availableFriends: [
            testUserProfile(uid: 'member', displayName: 'Cecilia'),
            testUserProfile(uid: 'outsider', displayName: 'David'),
          ],
          memberIds: const {'member'},
          invitations: _NoInvitations(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Cecila');
    await tester.pumpAndSettle();
    expect(find.text('Cecilia'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Davdi');
    await tester.pumpAndSettle();
    expect(find.text('David'), findsOneWidget);
  });
}
