// P3-U1: undo belongs to the operation, classed by recoverability
// (BUT-954).
//
// Every class-1 undo goes through SnackBarUtils.showUndo / UndoSnackBar, which
// own the 7 s window and the "Ångra" label. A hand-rolled SnackBarAction with
// `commonUndo` anywhere else is how the copies drifted to 4, 5 and 7 seconds,
// so this test reddens on the next one.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The one file allowed to read `commonUndo` for a snackbar.
const _primitive = 'lib/core/utils/snackbar_utils.dart';

/// Not a snackbar: the line at the top of the shopping list after the list
/// followed the week menu carries Ångra until the list is left, with no
/// window (Malin 2026-10-31, decision card variant A).
const _weekListFollowNotice =
    'lib/views/unified_shopping/widgets/week_list_follow_notice_bar.dart';

/// Not a snackbar either: the line under "Portioner" after "Räkna om" carries
/// Ångra until an ingredient is typed in, with no window (Malin 2026-12-23,
/// decision card "Ja, bygg så").
const _portionAmountsRow =
    'lib/widgets/recipe/recipe_form/portion_amounts_row.dart';

/// Not a snackbar: the row's own button on "Skillnader mot originalet" takes
/// back a choice that nothing has been saved from (Malin 2026-12-24, sketch
/// "En knapp per rad").
const _comparedRecipe = 'lib/widgets/recipe/compared_recipe.dart';

// The week menu's 30 s conflict snackbar no longer reads `commonUndo`: its
// action carries the drawn words "Behåll min"
// so the primitive is the only reader left.

void main() {
  test('every undo label is read by the primitive alone', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/l10n/')) continue;
      // "Dölj delat innehåll" is no longer an exception: PQ-07 = A
      // (produktbeslut 2026-09-23) puts its Ångra on the primitive too.
      if (path == _primitive ||
          path == _weekListFollowNotice ||
          path == _portionAmountsRow ||
          path == _comparedRecipe) {
        continue;
      }
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('.commonUndo')) {
          offenders.add('$path:${i + 1}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Class-1 undo must use SnackBarUtils.showUndo or '
          'UndoSnackBar.capture(context).show — they fix the window to '
          'kUndoWindow (7 s) and the label to commonUndo.',
    );
  });

  test('no deferred commit runs on a timer of its own', () {
    // A delayed-commit delete must commit when its snackbar closes. Flutter
    // starts a snackbar's timer after the entrance animation and only at the
    // head of the queue, so any parallel Timer, even one reading kUndoWindow,
    // lands while Ångra is still on screen.
    for (final path in [
      'lib/viewmodels/recipe_list/recipe_delete_manager.dart',
      'lib/views/recipe_detail/handlers/recipe_management_handler.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(
        RegExp(r'Timer\(').hasMatch(source),
        isFalse,
        reason: '$path must commit when the undo snackbar closes',
      );
    }
    for (final path in [
      'lib/views/recipe_detail/handlers/recipe_management_handler.dart',
      'lib/views/mina_recept_view.dart',
      'lib/views/mina_recept/selection_app_bar.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(
        source,
        isNot(contains('kUndoWindow')),
        reason: '$path must not time its own commit',
      );
      expect(
        RegExp(r'show(Undo)?Deferred\(').hasMatch(source),
        isTrue,
        reason: '$path commits through UndoSnackBar.showDeferred',
      );
    }
  });

  test('an add to the shopping list is undone by its row id', () {
    // P4-U11: add is class 1 with a 7 s "Ångra". The
    // add dialog asks for the new row's id and hands Ångra a removal of
    // exactly that row, on the list it was added to, through the primitive,
    // never by name or position.
    final source = File(
      'lib/views/unified_shopping/widgets/dialogs/shopping_item_dialogs.dart',
    ).readAsStringSync();
    expect(source, contains('addItemWithId('));
    expect(
      RegExp(
        r'AddedItemNotice\.show\(\s*context,\s*added,\s*'
        r'remove:\s*\(\)\s*=>\s*viewModel\.removeItem\(id, listId: listId\)',
      ).hasMatch(source),
      isTrue,
    );
    final notice = File(
      'lib/widgets/shopping/added_item_notice.dart',
    ).readAsStringSync();
    expect(notice, contains('SnackBarUtils.showUndo('));
    expect(
      RegExp(
        r'onUndo:\s*\(\)\s*=>\s*unawaited\(\s*\(typed == null \? remove\(\)',
      ).hasMatch(notice),
      isTrue,
    );
  });
}
