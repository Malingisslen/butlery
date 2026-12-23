/// A recipe invitation is a `social_requests` row only the server writes. One
/// that came through a group has no `fromUserId`.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/social_request.dart';

Map<String, dynamic> _row({bool viaGroup = false}) => {
  'type': 'recipeInvitation',
  if (!viaGroup) 'fromUserId': 'anna',
  'recipeOwnerId': 'anna',
  'toUserId': 'bob',
  'status': 'pending',
  'message': viaGroup ? null : 'Prova den här',
  'recipeId': 'r1',
  'recipeTitle': 'Lasagne',
  'recipeImageUrl': 'https://example.com/l.jpg',
  'timeMinutes': 45,
  'portions': 4,
  'viaGroupId': viaGroup ? 'g1' : null,
  'viaGroupName': viaGroup ? 'Grannarna' : null,
  'fromUserName': 'Anna',
};

void main() {
  test('reads as its own type and never as a friend request', () {
    final r = SocialRequest.fromMap('i', _row());

    expect(r.isRecipeInvitation, isTrue);
    expect(r.isFriendRequest, isFalse);
    expect(r.isGroupInvitation, isFalse);
    expect(r.isListInvitation, isFalse);
    expect(r.isRecipeShareRequest, isFalse);
    expect(r.recipeOwnerId, 'anna');
    expect(r.recipeTitle, 'Lasagne');
    expect(r.recipeImageUrl, 'https://example.com/l.jpg');
    expect(r.timeMinutes, 45);
    expect(r.portions, 4);
    expect(r.viaGroupId, isNull);
  });

  test('a row through a group is read without fromUserId', () {
    final r = SocialRequest.fromMap('i', _row(viaGroup: true));

    expect(r.fromUserId, isEmpty);
    expect(r.recipeOwnerId, 'anna');
    expect(r.viaGroupId, 'g1');
    expect(r.viaGroupName, 'Grannarna');
  });

  test('copyWith and a round trip keep the fields', () {
    final r = SocialRequest.fromMap('i', _row(viaGroup: true));
    for (final again in [
      r.copyWith(status: SocialRequestStatus.rejected),
      SocialRequest.fromMap('i', r.toFirestore()),
    ]) {
      expect(again.type, SocialRequestType.recipeInvitation);
      expect(again.recipeOwnerId, 'anna');
      expect(again.recipeImageUrl, r.recipeImageUrl);
      expect(again.timeMinutes, 45);
      expect(again.portions, 4);
      expect(again.viaGroupId, 'g1');
      expect(again.viaGroupName, 'Grannarna');
    }
  });

  test('the other types write none of the invitation keys', () {
    final friend = SocialRequest.friendRequest(fromUserId: 'a', toUserId: 'b');

    expect(
      friend.toFirestore().keys,
      isNot(
        anyElement(
          isIn([
            'recipeOwnerId',
            'recipeImageUrl',
            'timeMinutes',
            'portions',
            'viaGroupId',
            'viaGroupName',
          ]),
        ),
      ),
    );
  });
}
