/// BUT-2321: from the group's own page a finished leave shows the flow's words
/// and goes to the groups tab. What each handover outcome says is pinned by
/// behaviour in `test/widget/family/leave_household_row_test.dart`; the page's
/// body needs half a dozen services to build, so its own part is read from the
/// source, comments stripped.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a finished leave says so and opens the groups tab', () {
    final source = File(
      'lib/views/social/group_detail_view.dart',
    ).readAsStringSync().replaceAll(RegExp(r'//.*'), '');
    final start = source.indexOf('LeaveGroupFlow.run(');
    expect(start, greaterThan(-1), reason: 'the leave flow is gone');
    final call = source.substring(
      start,
      source.indexOf('Widget build(', start),
    );
    expect(call, contains('SnackBarUtils.showSuccess(context, message)'));
    expect(call, contains('Navigator.pushReplacementNamed'));
    expect(call, contains("'/friends'"));
    expect(call, contains("{'tabIndex': 2}"));
    expect(call, isNot(contains('asHousehold')));
  });

  test('the flow gives a group and a household their own closing words', () {
    final flow = File(
      'lib/widgets/social/groups/leave_group_flow.dart',
    ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
    expect(
      flow,
      contains(
        'asHousehold ? l10n.householdYouLeft '
        ': l10n.groupOwnershipTransferredAndLeft',
      ),
    );
    expect(
      flow,
      contains('asHousehold ? l10n.householdYouLeft : l10n.groupYouLeftGroup'),
    );
  });
}
