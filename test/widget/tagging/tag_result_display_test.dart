import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../test_support/semantics_announcement.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/tagging/allergen_status_badge.dart';
import 'package:butlery/widgets/tagging/dietary_status_badge.dart';
import 'package:butlery/widgets/tagging/tag_result_display.dart';

import '../../infrastructure/helpers/tagging_test_helper.dart';
import '../../infrastructure/helpers/widget_test_app.dart';
import 'package:butlery/theme/app_colors.dart';
import 'package:butlery/widgets/common/feedback/inline_warning.dart';

void main() {
  group('TagResultDisplay', () {
    testWidgets('a result that settled nothing says "Ej kontrollerat"', (
      tester,
    ) async {
      final result = TaggingTestHelper.createTagResult(
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TagResultDisplay), findsOneWidget);
      expect(find.text('Ej kontrollerat'), findsOneWidget);
      expect(find.text('Inga av dina allergener hittades'), findsNothing);
    });

    testWidgets('isDegraded: true shows degraded warning', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
            isDegraded: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Degraded warning uses warning_amber icon
      expect(find.byIcon(ButleryIcons.triangleAlert), findsOneWidget);
    });

    testWidgets(
      'outdated version shows retag banner and update button calls onRetagRequested',
      (tester) async {
        bool retagCalled = false;
        final result = TaggingTestHelper.createTagResult(
          generatorVersion: '0.0.1',
        );
        await tester.pumpWidget(
          createLocalizedTestApp(
            wrapInScrollView: true,
            child: TagResultDisplay(
              tagResult: result,
              allergenStatusOf: result.getAllergenStatus,
              dietaryStatusOf: result.getDietaryStatus,
              onRetagRequested: () => retagCalled = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Retag banner has an update icon
        expect(find.byIcon(ButleryIcons.refreshCw), findsOneWidget);

        // Find and tap the update button
        final updateButton = find.byType(TextButton);
        expect(updateButton, findsOneWidget);
        await tester.tap(updateButton);
        expect(retagCalled, isTrue);
      },
    );

    testWidgets('hasDraftIngredients shows unverified warning', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        hasDraftIngredients: true,
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Draft warning uses info_outline icon
      expect(find.byIcon(ButleryIcons.info), findsAtLeastNWidgets(1));
    });

    testWidgets('showCoverage: false hides coverage section', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        allergenStatus: {'gluten': TriState.free},
        coverage: 0.8,
        unknownIngredients: ['unknown1'],
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
            showCoverage: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No analytics icon (coverage section header)
      expect(find.byIcon(ButleryIcons.barChart), findsNothing);
    });

    testWidgets('coverage section visible when showCoverage: true', (
      tester,
    ) async {
      final result = TaggingTestHelper.createTagResult(
        allergenStatus: {'gluten': TriState.free},
        coverage: 0.8,
        unknownIngredients: ['unknown1'],
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
            showCoverage: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(ButleryIcons.barChart), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
    });

    testWidgets('unknown ingredients row tappable when callback provided', (
      tester,
    ) async {
      bool tapped = false;
      final result = TaggingTestHelper.createTagResult(
        allergenStatus: {'gluten': TriState.free},
        coverage: 0.8,
        unknownIngredients: ['unknown1'],
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
            onUnknownIngredientsTap: () => tapped = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Chevron indicates tappable
      expect(find.byIcon(ButleryIcons.chevronRight), findsOneWidget);

      // Tap the unknown ingredients row
      await tester.tap(find.byIcon(ButleryIcons.triangleAlert));
      expect(tapped, isTrue);
    });

    testWidgets(
      'the unknown-ingredients row is a 48 dp tap target only when it '
      'has a callback, and announces its count once',
      (tester) async {
        final result = TaggingTestHelper.createTagResult(
          allergenStatus: {'gluten': TriState.free},
          coverage: 0.8,
          unknownIngredients: ['unknown1'],
          generatorVersion: '2.0.0',
        );
        Future<void> pump({VoidCallback? onTap}) async {
          await tester.pumpWidget(
            createLocalizedTestApp(
              wrapInScrollView: true,
              child: TagResultDisplay(
                tagResult: result,
                allergenStatusOf: result.getAllergenStatus,
                dietaryStatusOf: result.getDietaryStatus,
                onUnknownIngredientsTap: onTap,
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        final handle = tester.ensureSemantics();
        await pump();
        expect(find.byType(ButleryTapTarget), findsNothing);
        final plain = find.bySemanticsLabel(RegExp('okänd'));
        expect(plain, findsOneWidget);
        expectNothingAnnouncedTwice(tester, plain);

        await pump(onTap: () {});
        final tappable = find.bySemanticsLabel(RegExp('okänd'));
        expect(tappable, findsOneWidget);
        expectNothingAnnouncedTwice(tester, tappable);
        handle.dispose();
        expect(find.byType(ButleryTapTarget), findsOneWidget);
        expect(
          tester.getSize(find.byType(ButleryTapTarget)).height,
          greaterThanOrEqualTo(48),
        );
      },
    );

    testWidgets('userAllergenPrefs filters badge set', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        allergenStatus: {
          'gluten': TriState.free,
          'mjölk': TriState.contains,
          'ägg': TriState.free,
        },
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
            userAllergenPrefs: const {'gluten'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only gluten badge should be shown (mjölk and ägg filtered out)
      // AllergenStatusBadge renders check_circle_outline for FREE
      expect(find.byIcon(ButleryIcons.circleCheck), findsOneWidget);
    });

    // BUT-1895 item 3. Dropping UNKNOWN from the detail view is a decided call
    // (ACCEPTED_DEVIATIONS.md, 2026-06-22), and until now no test
    // fed an UNKNOWN status in and checked that nothing was drawn for it — so
    // restoring the grey badges here would have stayed green while silently
    // breaking a written decision.
    //
    // The discriminating pair is the point: the SAME allergen, tracked by the
    // SAME user, drawn when FREE and absent when UNKNOWN. A one-sided test
    // passes just as well against a row that draws nothing at all.
    testWidgets('a tracked allergen with UNKNOWN status draws no badge', (
      tester,
    ) async {
      final unknown = TaggingTestHelper.createTagResult(
        allergenStatus: const {'gluten': TriState.unknown},
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: unknown,
            allergenStatusOf: unknown.getAllergenStatus,
            dietaryStatusOf: unknown.getDietaryStatus,
            userAllergenPrefs: const {'gluten'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Asserted on the BADGE, not on the FREE/CONTAINS icons. The first
      // version of this case checked those two icons and survived deleting the
      // filter outright: an UNKNOWN badge renders its own third icon, so
      // "neither of the two settled icons is present" is true whether the row
      // filtered the allergen out or drew a grey question mark for it.
      expect(find.byType(AllergenStatusBadge), findsNothing);
    });

    testWidgets('the same tracked allergen DOES draw when it is settled', (
      tester,
    ) async {
      final settled = TaggingTestHelper.createTagResult(
        allergenStatus: const {'gluten': TriState.free},
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: settled,
            allergenStatusOf: settled.getAllergenStatus,
            dietaryStatusOf: settled.getDietaryStatus,
            userAllergenPrefs: const {'gluten'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byType(AllergenStatusBadge),
        findsOneWidget,
        reason:
            'without this control the UNKNOWN case above would pass against a '
            'row that had stopped drawing anything',
      );
      expect(find.byIcon(ButleryIcons.circleCheck), findsOneWidget);
    });

    testWidgets('a diet the verdict reads UNKNOWN is not shown as held, '
        'although the raw result says FREE', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        dietaryStatus: {'vegetarisk': TriState.free},
        generatorVersion: '2.0.0',
      );
      Future<void> pump(TriState Function(String) dietaryStatusOf) async {
        await tester.pumpWidget(
          createLocalizedTestApp(
            wrapInScrollView: true,
            child: TagResultDisplay(
              tagResult: result,
              allergenStatusOf: result.getAllergenStatus,
              dietaryStatusOf: dietaryStatusOf,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      List<String> shownDiets() => tester
          .widgetList<DietaryStatusBadge>(find.byType(DietaryStatusBadge))
          .map((b) => b.diet)
          .toList();

      await pump((_) => TriState.free);
      expect(shownDiets(), contains('vegetarisk'));

      await pump(
        (key) => key == 'vegetarisk' ? TriState.unknown : TriState.free,
      );
      expect(shownDiets(), isNot(contains('vegetarisk')));
    });

    testWidgets('a diet the person follows is badged with the verdict\'s '
        'status, not the raw one', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        dietaryStatus: {'vegetarisk': TriState.free},
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: (_) => TriState.unknown,
            userDietaryPrefs: const {'vegetarisk'},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final badge = tester
          .widgetList<DietaryStatusBadge>(find.byType(DietaryStatusBadge))
          .singleWhere((b) => b.diet == 'vegetarisk');
      expect(badge.status, TriState.unknown);
    });

    testWidgets('AllergenDisclaimer always renders', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AllergenDisclaimer), findsOneWidget);
    });

    testWidgets('a page that shows the disclaimer itself can leave it out', (
      tester,
    ) async {
      final result = TaggingTestHelper.createTagResult(
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
            showDisclaimer: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AllergenDisclaimer), findsNothing);
    });

    // BUT-1821: warning text on paper takes text.warning; the gold warning
    // token is for icons only.
    testWidgets('the unknown-ingredients text is text.warning', (
      tester,
    ) async {
      final result = TaggingTestHelper.createTagResult(
        allergenStatus: {'gluten': TriState.free},
        coverage: 0.8,
        unknownIngredients: ['unknown1'],
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final row = find.ancestor(
        of: find.byIcon(ButleryIcons.triangleAlert),
        matching: find.byType(Row),
      );
      final text = tester.widget<Text>(
        find.descendant(of: row.first, matching: find.byType(Text)),
      );
      expect(text.style?.color, AppColors.textWarning);
    });

    testWidgets('a mid coverage percentage is text.warning', (tester) async {
      final result = TaggingTestHelper.createTagResult(
        allergenStatus: {'gluten': TriState.free},
        coverage: 0.5,
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
            showCoverage: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final text = tester.widget<Text>(find.text('50%'));
      expect(text.style?.color, AppColors.textWarning);
    });

    testWidgets('the unverified-ingredients warning text is text.warning', (
      tester,
    ) async {
      final result = TaggingTestHelper.createTagResult(
        hasDraftIngredients: true,
        generatorVersion: '2.0.0',
      );
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: TagResultDisplay(
            tagResult: result,
            allergenStatusOf: result.getAllergenStatus,
            dietaryStatusOf: result.getDietaryStatus,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final warning = find.byType(InlineWarning);
      final text = tester.widget<Text>(
        find.descendant(of: warning, matching: find.byType(Text)),
      );
      expect(text.style?.color, AppColors.textWarning);
    });
  });
}
