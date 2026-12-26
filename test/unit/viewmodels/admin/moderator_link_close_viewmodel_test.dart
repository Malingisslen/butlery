// BUT-681: the link close flow keeps an answer tied to the link it was for.
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/social/report_reason.dart';
import 'package:butlery/services/moderation/moderation_appeals_service.dart';
import 'package:butlery/viewmodels/admin/moderator_link_close_viewmodel.dart';

class _MockAppeals extends Mock implements ModerationAppealsService {}

const _found = ReportedRecipeLink(title: 'Lasagne', open: true, closed: false);
const _stopped = ReportedRecipeLink(title: 'Lasagne', open: true, closed: true);

void main() {
  late _MockAppeals appeals;
  late ModeratorLinkCloseViewModel vm;

  setUp(() {
    appeals = _MockAppeals();
    vm = ModeratorLinkCloseViewModel(service: appeals);
    when(
      () => appeals.closeReportedRecipeLink('abc'),
    ).thenAnswer((_) async => _found);
    when(
      () => appeals.closeReportedRecipeLink('abc', reason: ReportReason.spam),
    ).thenAnswer((_) async => _stopped);
  });

  tearDown(() => vm.dispose());

  test('an empty field looks nothing up', () async {
    vm.setLink('   ');
    await vm.lookUp();

    expect(vm.canLookUp, isFalse);
    verifyNever(() => appeals.closeReportedRecipeLink(any()));
  });

  test('closing needs a looked-up link and a reason', () async {
    vm.setLink(' abc ');
    await vm.lookUp();
    expect(vm.found, _found);
    expect(vm.canClose, isFalse);
    expect(await vm.close(), isFalse);

    vm.setReason(ReportReason.spam);
    expect(vm.canClose, isTrue);
    expect(await vm.close(), isTrue);
  });

  test('editing the link forgets the answer and the reason', () async {
    vm.setLink('abc');
    await vm.lookUp();
    vm.setReason(ReportReason.spam);

    vm.setLink('abcd');

    expect(vm.found, isNull);
    expect(vm.reason, isNull);
    expect(vm.canClose, isFalse);
  });

  test('a refused look-up names why', () async {
    when(
      () => appeals.closeReportedRecipeLink('nope'),
    ).thenThrow(const RecipeLinkException(RecipeLinkFailure.notFound));
    vm.setLink('nope');

    await vm.lookUp();

    expect(vm.failure, RecipeLinkFailure.notFound);
    expect(vm.found, isNull);
    expect(vm.isLoading, isFalse);
  });

  test('a failed close keeps the link and reason for another try', () async {
    when(
      () => appeals.closeReportedRecipeLink('abc', reason: ReportReason.spam),
    ).thenThrow(Exception('offline'));
    vm.setLink('abc');
    await vm.lookUp();
    vm.setReason(ReportReason.spam);

    expect(await vm.close(), isFalse);

    expect(vm.failure, RecipeLinkFailure.other);
    expect(vm.canClose, isTrue);
  });
}
