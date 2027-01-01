/// Ingredient sections (PR #211) — the sectioned editor widget.
///
/// Covers the visible contract: heading rows carry Semantics(header: true)
/// (criterion 11, the form surface), the heading delete announces the
/// heading-specific label (not the ingredient-delete one), the
/// "Lägg till rubrik" button appears, and the non-drag "Flytta till rubrik"
/// affordance shows only once a heading exists (criterion 12). Interaction
/// wiring (reorder → callback) is proven at the model level
/// (ingredient_section_state_test.dart); this is the render/a11y layer.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/widgets/recipe/recipe_form/sectioned_ingredient_list_builder.dart';

import '../../infrastructure/helpers/widget_test_app.dart';
import '../../test_support/semantics_announcement.dart';

void main() {
  late TextEditingController line1;
  late TextEditingController line2;
  late TextEditingController heading;

  setUp(() {
    line1 = TextEditingController(text: '5 dl vetemjöl');
    line2 = TextEditingController(text: '75 g smör');
    heading = TextEditingController(text: 'Deg');
  });

  tearDown(() {
    line1.dispose();
    line2.dispose();
    heading.dispose();
  });

  Widget build({
    required List<IngredientRow> rows,
    required List<TextEditingController> lineControllers,
    bool canAddHeading = true,
    void Function(String id)? onRemoveHeading,
    void Function(int index)? onRemoveLine,
    void Function(int index)? onMergeWithNext,
    String? Function(String id)? headingSubtitleFor,
    Widget? Function(String id)? headingTrailingFor,
    Widget? footer,
  }) => createLocalizedTestApp(
    wrapInScrollView: true,
    child: SectionedIngredientListBuilder(
      label: 'Ingrediens',
      rows: rows,
      lineControllers: lineControllers,
      headingControllerFor: (_) => heading,
      onLineChanged: (_, __) {},
      onAddLine: () {},
      onLastLineFilled: () {},
      onRemoveLine: onRemoveLine ?? (_) {},
      onReorder: (_, __) {},
      onAddHeading: () {},
      onRemoveHeading: onRemoveHeading ?? (_) {},
      onMoveLineToSection: (_, __) {},
      canAddHeading: canAddHeading,
      onMergeWithNext: onMergeWithNext,
      headingSubtitleFor: headingSubtitleFor,
      headingTrailingFor: headingTrailingFor,
      footer: footer,
    ),
  );

  testWidgets('heading row carries Semantics(header: true)', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      build(
        rows: const [HeadingRow('h0'), LineRow(), LineRow()],
        lineControllers: [line1, line2],
      ),
    );

    // The heading field shows the label; its row is flagged as a header.
    final headingField = find.widgetWithText(TextField, 'Deg');
    expect(headingField, findsOneWidget);
    final headerNode = find.ancestor(
      of: headingField,
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && (w.properties.header ?? false),
      ),
    );
    expect(headerNode, findsOneWidget);
    handle.dispose();
  });

  testWidgets('heading delete announces the heading-specific label', (
    tester,
  ) async {
    // bySemanticsLabel requires the semantics tree to be enabled; enable it
    // here rather than relying on a preceding test leaving it on (that made
    // this test order-dependent and flaky in isolation).
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      build(
        rows: const [HeadingRow('h0'), LineRow(), LineRow()],
        lineControllers: [line1, line2],
      ),
    );
    // "Ta bort rubrik" (remove heading), NOT the ingredient delete. Match by
    // regex: the node label merges the wrapping Semantics(label:) with the
    // IconButton tooltip, so an exact-string match is frame-timing brittle.
    expect(find.bySemanticsLabel(RegExp('Ta bort rubrik')), findsWidgets);
    handle.dispose();
  });

  testWidgets('a filled heading field is a header text field, named once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      build(
        rows: const [HeadingRow('h0'), LineRow()],
        lineControllers: [line1],
      ),
    );

    final headingNode = tester.getSemantics(
      find.widgetWithText(TextField, 'Deg'),
    );
    final data = headingNode.getSemanticsData();
    expect(data.flagsCollection.isTextField, isTrue);
    expect(data.flagsCollection.isHeader, isTrue);
    // Its text is the whole announcement: the delete button's label must not
    // bleed into the field's node.
    expect(announcedLines(tester, find.widgetWithText(TextField, 'Deg')), [
      'Deg',
    ]);

    final lineData = tester
        .getSemantics(find.widgetWithText(TextFormField, '5 dl vetemjöl'))
        .getSemanticsData();
    expect(lineData.flagsCollection.isHeader, isFalse);
    handle.dispose();
  });

  testWidgets('the heading delete is one activatable button node', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    String? removed;
    await tester.pumpWidget(
      build(
        rows: const [HeadingRow('h0'), LineRow()],
        lineControllers: [line1],
        onRemoveHeading: (id) => removed = id,
      ),
    );

    final delete = find.bySemanticsLabel(RegExp('Ta bort rubrik'));
    expect(delete, findsOneWidget);
    expect(announcedLines(tester, delete), ['Ta bort rubrik']);
    expect(
      tester.getSemantics(delete).getSemanticsData().flagsCollection.isButton,
      isTrue,
    );
    expectActivatable(tester, delete);

    tester.semantics.tap(find.semantics.byLabel(RegExp('Ta bort rubrik')));
    expect(removed, 'h0');
    handle.dispose();
  });

  testWidgets('each line delete is one activatable button node', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    int? removed;
    await tester.pumpWidget(
      build(
        rows: const [LineRow(), LineRow()],
        lineControllers: [line1, line2],
        onRemoveLine: (i) => removed = i,
      ),
    );

    final delete = find.bySemanticsLabel(RegExp('Ta bort Ingrediens'));
    expect(delete, findsNWidgets(2));
    expect(announcedLines(tester, delete.first), ['Ta bort Ingrediens']);
    expectActivatable(tester, delete.first);

    tester.semantics.tap(
      find.semantics.byLabel(RegExp('Ta bort Ingrediens')).first,
    );
    expect(removed, 0);
    handle.dispose();
  });

  testWidgets('"Lägg till rubrik" button is shown', (tester) async {
    await tester.pumpWidget(
      build(
        rows: const [LineRow()],
        lineControllers: [line1],
      ),
    );
    expect(find.text('Lägg till rubrik'), findsOneWidget);
  });

  testWidgets('move-to-section menu appears only when a heading exists', (
    tester,
  ) async {
    // No heading → no "Flytta till rubrik" affordance.
    await tester.pumpWidget(
      build(
        rows: const [LineRow(), LineRow()],
        lineControllers: [line1, line2],
      ),
    );
    expect(find.byTooltip('Flytta till rubrik'), findsNothing);

    // With a heading → the affordance appears on the line rows.
    await tester.pumpWidget(
      build(
        rows: const [HeadingRow('h0'), LineRow(), LineRow()],
        lineControllers: [line1, line2],
      ),
    );
    expect(find.byTooltip('Flytta till rubrik'), findsWidgets);
  });

  group('"Flytta till rubrik" menu reports (row index, heading id)', () {
    late TextEditingController deg;
    late TextEditingController unnamed;
    late List<(int, String?)> moves;

    const rows = [HeadingRow('h0'), LineRow(), HeadingRow('h1'), LineRow()];

    setUp(() {
      deg = TextEditingController(text: 'Deg');
      unnamed = TextEditingController();
      moves = [];
    });

    tearDown(() {
      deg.dispose();
      unnamed.dispose();
    });

    Future<void> pump(WidgetTester tester) => tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
        child: SectionedIngredientListBuilder(
          label: 'Ingrediens',
          rows: rows,
          lineControllers: [line1, line2],
          headingControllerFor: (id) => id == 'h0' ? deg : unnamed,
          onLineChanged: (_, __) {},
          onAddLine: () {},
          onLastLineFilled: () {},
          onRemoveLine: (_) {},
          onReorder: (_, __) {},
          onAddHeading: () {},
          onRemoveHeading: (_) {},
          onMoveLineToSection: (row, id) => moves.add((row, id)),
          canAddHeading: true,
        ),
      ),
    );

    final menuItems = find.byType(BottomSheet);

    Future<void> openMenuOfLine(WidgetTester tester, int lineIndex) async {
      await tester.tap(find.byTooltip('Flytta till rubrik').at(lineIndex));
      await tester.pumpAndSettle();
    }

    testWidgets('"Ingen rubrik" moves that row out of every section', (
      tester,
    ) async {
      await pump(tester);

      await openMenuOfLine(tester, 1);
      await tester.tap(find.text('Ingen rubrik'));
      await tester.pumpAndSettle();

      expect(moves, [(3, null)]);
    });

    testWidgets('a heading entry moves that row under the heading id', (
      tester,
    ) async {
      await pump(tester);

      await openMenuOfLine(tester, 0);
      await tester.tap(
        find.descendant(
          of: menuItems,
          matching: find.text('Deg'),
        ),
      );
      await tester.pumpAndSettle();

      expect(moves, [(1, 'h0')]);
    });

    testWidgets('a heading without a label is offered under the hint text', (
      tester,
    ) async {
      await pump(tester);

      await openMenuOfLine(tester, 1);
      final entry = find.descendant(
        of: menuItems,
        matching: find.text('Rubrik, till exempel Deg'),
      );
      expect(entry, findsOneWidget);

      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(moves, [(3, 'h1')]);
    });

    testWidgets('the menu lists "Ingen rubrik" first, then each heading', (
      tester,
    ) async {
      await pump(tester);

      await openMenuOfLine(tester, 0);

      final labels = tester
          .widgetList<Text>(
            find.descendant(
              of: menuItems,
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data)
          .toList();
      expect(labels, ['Ingen rubrik', 'Deg', 'Rubrik, till exempel Deg']);
    });
  });

  testWidgets('renders line rows with their text', (tester) async {
    await tester.pumpWidget(
      build(
        rows: const [HeadingRow('h0'), LineRow(), LineRow()],
        lineControllers: [line1, line2],
      ),
    );
    expect(find.widgetWithText(TextFormField, '5 dl vetemjöl'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '75 g smör'), findsOneWidget);
  });
  group('unread lines', () {
    const partial = 'Bara en del kunde läsas, fyll i resten';
    const empty = 'Kunde inte läsas, fyll i';

    testWidgets('a marked line with text says only part was read', (
      tester,
    ) async {
      await tester.pumpWidget(
        build(
          rows: const [LineRow(unread: true), LineRow()],
          lineControllers: [line1, line2],
        ),
      );

      expect(find.byKey(const ValueKey('ing_unread_note_0')), findsOneWidget);
      expect(find.text(partial), findsOneWidget);
      expect(find.text(empty), findsNothing);
      expect(find.byKey(const ValueKey('ing_unread_note_1')), findsNothing);
    });

    testWidgets('a marked empty line shows the note and the hint', (
      tester,
    ) async {
      final blank = TextEditingController();
      addTearDown(blank.dispose);
      await tester.pumpWidget(
        build(
          rows: const [LineRow(), LineRow(unread: true)],
          lineControllers: [line1, blank],
        ),
      );

      expect(find.byKey(const ValueKey('ing_unread_note_1')), findsOneWidget);
      // The note and the empty field's hint carry the same sentence.
      expect(find.text(empty), findsNWidgets(2));
      expect(find.text(partial), findsNothing);
    });

    testWidgets('unmarked lines show no note', (tester) async {
      await tester.pumpWidget(
        build(
          rows: const [LineRow(), LineRow()],
          lineControllers: [line1, line2],
        ),
      );

      expect(find.text(empty), findsNothing);
      expect(find.text(partial), findsNothing);
    });

    testWidgets('the note is exposed to screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        build(
          rows: const [LineRow(unread: true)],
          lineControllers: [line1],
        ),
      );

      expect(find.bySemanticsLabel(RegExp(partial)), findsOneWidget);
      handle.dispose();
    });
  });

  group('crossed-out lines (BUT-2602)', () {
    const struck = 'Ser överstruken ut. Ta bort raden om den inte ska med.';

    testWidgets('only the marked row says so, and a screen reader hears it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        build(
          rows: const [LineRow(), LineRow(struck: true)],
          lineControllers: [line1, line2],
        ),
      );

      expect(find.byKey(const ValueKey('ing_struck_note_0')), findsNothing);
      expect(find.byKey(const ValueKey('ing_struck_note_1')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(struck)), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a partly read row says both things', (tester) async {
      await tester.pumpWidget(
        build(
          rows: const [LineRow(unread: true, struck: true)],
          lineControllers: [line1],
        ),
      );

      expect(line1.text.trim(), isNotEmpty);
      expect(find.byKey(const ValueKey('ing_unread_note_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ing_struck_note_0')), findsOneWidget);
    });

    testWidgets('a row that could not be read either does not say that twice', (
      tester,
    ) async {
      final blank = TextEditingController();
      addTearDown(blank.dispose);
      await tester.pumpWidget(
        build(
          rows: const [LineRow(unread: true, struck: true)],
          lineControllers: [blank],
        ),
      );

      expect(find.text(struck), findsOneWidget);
      // Only the empty field's own hint.
      expect(find.text('Kunde inte läsas, fyll i'), findsOneWidget);
    });
  });

  group('merge link between steps (BUT-2518)', () {
    testWidgets('shows under a line whose next row is a line, and merges '
        'by line index', (tester) async {
      final merged = <int>[];
      await tester.pumpWidget(
        build(
          rows: const [LineRow(), LineRow()],
          lineControllers: [line1, line2],
          onMergeWithNext: merged.add,
        ),
      );

      expect(find.byKey(const ValueKey('step-merge-0')), findsOneWidget);
      // Not under the last line.
      expect(find.byKey(const ValueKey('step-merge-1')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('step-merge-0')));
      expect(merged, [0]);
    });

    testWidgets('is not shown when a heading sits between the two lines', (
      tester,
    ) async {
      await tester.pumpWidget(
        build(
          rows: const [LineRow(), HeadingRow('h0'), LineRow()],
          lineControllers: [line1, line2],
          onMergeWithNext: (_) {},
        ),
      );

      expect(find.text('Deg'), findsOneWidget); // heading is on screen
      expect(find.byKey(const ValueKey('step-merge-0')), findsNothing);
    });

    testWidgets('is not shown without onMergeWithNext', (tester) async {
      await tester.pumpWidget(
        build(
          rows: const [LineRow(), LineRow()],
          lineControllers: [line1, line2],
        ),
      );

      expect(find.byKey(const ValueKey('step-merge-0')), findsNothing);
    });
  });

  group('baked-in part slots (BUT-2519)', () {
    const twoHeadings = [
      HeadingRow('h0'),
      LineRow(),
      HeadingRow('h1'),
      LineRow(),
    ];

    testWidgets('a heading subtitle shows under that heading only', (
      tester,
    ) async {
      await tester.pumpWidget(
        build(
          rows: twoHeadings,
          lineControllers: [line1, line2],
          headingSubtitleFor: (id) =>
              id == 'h0' ? 'från ditt recept · 1 sats' : null,
        ),
      );

      expect(find.text('från ditt recept · 1 sats'), findsOneWidget);
      final subtitleY = tester
          .getTopLeft(find.text('från ditt recept · 1 sats'))
          .dy;
      final h0Y = tester.getTopLeft(find.byKey(const ValueKey('hdr_h0'))).dy;
      final h1Y = tester.getTopLeft(find.byKey(const ValueKey('hdr_h1'))).dy;
      expect(subtitleY, greaterThan(h0Y));
      expect(subtitleY, lessThan(h1Y));
    });

    testWidgets('a heading trailing widget replaces the delete button of '
        'that heading only', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        build(
          rows: twoHeadings,
          lineControllers: [line1, line2],
          headingTrailingFor: (id) =>
              id == 'h0' ? const SizedBox(key: ValueKey('trailing_h0')) : null,
        ),
      );

      expect(find.byKey(const ValueKey('trailing_h0')), findsOneWidget);
      final h0 = find.byKey(const ValueKey('hdr_h0'));
      final h1 = find.byKey(const ValueKey('hdr_h1'));
      expect(
        find.descendant(
          of: h0,
          matching: find.bySemanticsLabel(RegExp('Ta bort rubrik')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: h1,
          matching: find.bySemanticsLabel(RegExp('Ta bort rubrik')),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('a footer shows below the add-heading button', (tester) async {
      await tester.pumpWidget(
        build(
          rows: const [LineRow()],
          lineControllers: [line1],
          footer: const SizedBox(
            key: ValueKey('footer'),
            height: 20,
            width: 20,
          ),
        ),
      );

      final footerY = tester
          .getTopLeft(find.byKey(const ValueKey('footer')))
          .dy;
      final addY = tester.getTopLeft(find.text('Lägg till rubrik')).dy;
      expect(footerY, greaterThan(addY));
    });

    testWidgets('without the slots nothing extra is drawn', (tester) async {
      await tester.pumpWidget(
        build(rows: twoHeadings, lineControllers: [line1, line2]),
      );

      expect(find.text('från ditt recept · 1 sats'), findsNothing);
      expect(find.byKey(const ValueKey('footer')), findsNothing);
    });
  });
}
