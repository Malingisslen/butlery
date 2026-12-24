import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/tagging/personal_tag.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/search_filter/personal_tag_filter_chips.dart';
import 'package:butlery/widgets/common/state_widget.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/semantics_announcement.dart';

PersonalTag _tag(String id, String name) {
  final now = DateTime(2026, 1, 1);
  return PersonalTag(id: id, name: name, createdAt: now, updatedAt: now);
}

void main() {
  final testTags = [
    _tag('tag-1', 'Favoriter'),
    _tag('tag-2', 'Snabblagat'),
    _tag('tag-3', 'Helg'),
  ];

  group('PersonalTagFilterChipsWidget', () {
    testWidgets('renders include chips for all provided tags', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {},
            onToggle: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Favoriter'), findsOneWidget);
      expect(find.text('Snabblagat'), findsOneWidget);
      expect(find.text('Helg'), findsOneWidget);
    });

    testWidgets('selected chip shows checkmark', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {'tag-1'},
            onToggle: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // FilterChip with selected=true renders a checkmark
      final chips = tester.widgetList<FilterChip>(find.byType(FilterChip));
      final selectedChip = chips.firstWhere(
        (c) => c.selected,
      );
      expect(selectedChip.showCheckmark, isTrue);
    });

    testWidgets('each chip is one screen-reader stop that names the action '
        'once and can be activated', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {'tag-1'},
            onToggle: (_) {},
            showExcludeSection: true,
            onExcludeToggle: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in ['Filtrera på Favoriter', 'Exkludera Favoriter']) {
        final chip = find.bySemanticsLabel(label);
        expect(chip, findsOneWidget);
        expectActivatable(tester, chip);
        expectNothingAnnouncedTwice(tester, chip);
      }
      handle.dispose();
    });

    testWidgets('tapping a chip calls onToggle with correct tag ID', (
      tester,
    ) async {
      String? tappedId;
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {},
            onToggle: (id) => tappedId = id,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Snabblagat'));
      expect(tappedId, 'tag-2');
    });

    testWidgets('exclude section renders when configured', (tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {},
            onToggle: (_) {},
            showExcludeSection: true,
            onExcludeToggle: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Exclude section has its own set of chips
      // Total FilterChips = 3 include + 3 exclude = 6
      expect(find.byType(FilterChip), findsNWidgets(6));
    });

    testWidgets('exclude section hidden when showExcludeSection is false', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {},
            onToggle: (_) {},
            showExcludeSection: false,
            onExcludeToggle: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only include chips
      expect(find.byType(FilterChip), findsNWidgets(3));
    });

    testWidgets('empty state shows create button when onManageTags provided', (
      tester,
    ) async {
      bool manageTapped = false;
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: const [],
            selectedTagIds: const {},
            onToggle: (_) {},
            onManageTags: () => manageTapped = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // P4-U03: the empty state is the shared StateWidget.empty, with the
      // one way forward as its action.
      expect(find.byType(StateWidget), findsOneWidget);
      expect(find.text('Skapa egna taggar'), findsOneWidget);
      await tester.tap(find.text('Skapa egna taggar'));
      expect(manageTapped, isTrue);
    });

    // BUT-2256: while the tags are still being read, an empty list is not
    // "the user has none" — the section says it is fetching instead.
    testWidgets('while loading, an empty list shows the loading state', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: const [],
            selectedTagIds: const {},
            onToggle: (_) {},
            onManageTags: () {},
            isLoading: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Hämtar dina taggar …'), findsOneWidget);
      expect(find.text('Inga egna taggar'), findsNothing);
      expect(find.text('Skapa egna taggar'), findsNothing);
    });

    testWidgets('loading with tags already present still shows the chips', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {},
            onToggle: (_) {},
            isLoading: true,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Favoriter'), findsOneWidget);
      expect(find.text('Hämtar dina taggar …'), findsNothing);
    });

    testWidgets('empty state shows nothing when onManageTags is null', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: const [],
            selectedTagIds: const {},
            onToggle: (_) {},
            onManageTags: null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // SizedBox.shrink — no TextButton, no FilterChip
      expect(find.byType(TextButton), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
    });

    testWidgets('manage tags icon button calls onManageTags', (tester) async {
      bool called = false;
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: PersonalTagFilterChipsWidget(
            tags: testTags,
            selectedTagIds: const {},
            onToggle: (_) {},
            onManageTags: () => called = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final settingsButton = find.byIcon(ButleryIcons.settings);
      expect(settingsButton, findsOneWidget);
      await tester.tap(settingsButton);
      expect(called, isTrue);
    });
  });

  // P7-B4: the excluded chip:
  // no glyph, struck-through text.danger label, 1.5 px text.danger
  // edge; the off chip is a 1 px border.subtle outline with no glyph.
  for (final dark in [false, true]) {
    testWidgets('an excluded tag: struck-through danger label, 1.5 px danger '
        'border, no glyph, paper plate (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          wrapInScrollView: true,
          child: Theme(
            data: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            child: PersonalTagFilterChipsWidget(
              tags: testTags,
              selectedTagIds: const {},
              onToggle: (_) {},
              showExcludeSection: true,
              excludedTagIds: const {'tag-1'},
              onExcludeToggle: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cs = (dark ? AppTheme.darkTheme : AppTheme.lightTheme).colorScheme;
      final chips = tester.widgetList<FilterChip>(find.byType(FilterChip));
      final excluded = chips.singleWhere((c) => c.selected);
      expect(excluded.selectedColor, cs.surface);
      // U-05: a resting chip is light green.
      expect(excluded.backgroundColor, cs.surfaceContainerHighest);
      expect(excluded.showCheckmark, isFalse);
      expect(excluded.side!.color, cs.error);
      expect(excluded.side!.width, 1.5);
      expect(excluded.avatar, isNull);
      expect(excluded.labelStyle!.color, cs.error);
      expect(excluded.labelStyle!.decoration, TextDecoration.lineThrough);
      expect(
        excluded.labelStyle!.fontWeight,
        AppTextStyles.bodyBold.fontWeight,
      );

      // Not excluded: the last chip belongs to the exclude row (it follows
      // the include row) and is a plain thin edge, no glyph.
      final plain = chips.last;
      expect(plain.selected, isFalse);
      expect(plain.avatar, isNull);
      expect(plain.side!.color, cs.outline);
      expect(plain.side!.width, 1);
    });
  }
}
