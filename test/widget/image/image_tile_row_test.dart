/// The recipe's pictures as a row of tiles: what a tap on each part asks for,
/// and when the plus tile is offered. Replaces the pins the old grid's
/// widgets carried, which now guard classes nothing draws.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/image/components/image_tile_row.dart';
import 'package:butlery/widgets/image/image_config.dart';

void main() {
  const urls = ['https://example.test/a.jpg', 'https://example.test/b.jpg'];

  Future<void> pump(
    WidgetTester tester, {
    List<String> imageUrls = urls,
    int maxImages = 5,
    bool isAdding = false,
    required List<String> calls,
    bool reorder = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: Scaffold(
          body: ImageTileRow(
            imageUrls: imageUrls,
            config: ImageConfig.recipeEdit(maxImages: maxImages),
            isAdding: isAdding,
            onAdd: () => calls.add('add'),
            onRemove: (i) => calls.add('remove $i'),
            onSetPrimary: (i) => calls.add('primary $i'),
            onOpen: (i) => calls.add('open $i'),
            onReorder: reorder
                ? (from, to) => calls.add('move $from $to')
                : null,
          ),
        ),
      ),
    );
  }

  testWidgets('the primary tile opens, another tile becomes primary', (
    tester,
  ) async {
    final calls = <String>[];
    await pump(tester, calls: calls);

    await tester.tap(find.byKey(const ValueKey('image-tile-0')));
    // The cross takes the top-right corner of a small tile; tap its
    // bottom-left.
    await tester.tapAt(
      tester.getBottomLeft(find.byKey(const ValueKey('image-tile-1'))) +
          const Offset(8, -8),
    );

    expect(calls, ['open 0', 'primary 1']);
  });

  testWidgets('the cross removes exactly its own picture', (tester) async {
    final calls = <String>[];
    await pump(tester, calls: calls);

    final cross = find.descendant(
      of: find.byKey(const ValueKey('image-tile-1')),
      matching: find.byType(InkWell),
    );
    await tester.tap(cross);

    expect(calls, ['remove 1']);
  });

  testWidgets('only the first tile is the large cover and carries the label', (
    tester,
  ) async {
    await pump(tester, calls: []);

    expect(find.text('Omslag'), findsOneWidget);
    expect(find.text('primär'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('image-tile-0')),
        matching: find.text('Omslag'),
      ),
      findsOneWidget,
    );
    final cover = tester.getSize(find.byKey(const ValueKey('image-tile-0')));
    final small = tester.getSize(find.byKey(const ValueKey('image-tile-1')));
    expect(cover.width, greaterThan(small.width * 3));
    expect(cover.height, greaterThan(small.height * 2));
  });

  testWidgets('holding a small picture and dropping it on the cover moves it '
      'first', (tester) async {
    final calls = <String>[];
    await pump(tester, calls: calls, reorder: true);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('image-tile-1'))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('image-tile-0'))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(calls, ['move 1 0']);
    expect(find.textContaining('Håll och dra'), findsOneWidget);
  });

  testWidgets('without onReorder, and with one picture, nothing can be '
      'dragged', (tester) async {
    await pump(tester, calls: []);
    expect(find.byType(LongPressDraggable<int>), findsNothing);
    expect(
      find.textContaining('Håll och dra'),
      findsNothing,
    );

    await pump(tester, imageUrls: [urls.first], calls: [], reorder: true);
    expect(find.byType(LongPressDraggable<int>), findsNothing);
    expect(find.textContaining('Håll och dra'), findsNothing);
  });

  testWidgets('the plus tile asks to add, and is gone at the limit', (
    tester,
  ) async {
    final calls = <String>[];
    await pump(tester, calls: calls);

    final plus = find.bySemanticsLabel('Bild');
    final handle = tester.ensureSemantics();
    await tester.pump();
    await tester.tap(plus);
    expect(calls, ['add']);

    await pump(tester, maxImages: 2, calls: calls);
    await tester.pump();
    expect(find.bySemanticsLabel('Bild'), findsNothing);
    handle.dispose();
  });

  testWidgets('while a picture is added the plus tile waits and says so', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final calls = <String>[];
    await pump(tester, isAdding: true, calls: calls);
    await tester.pump();

    final node = tester.getSemantics(find.bySemanticsLabel('Bild'));
    expect(node.flagsCollection.isLiveRegion, isTrue);
    await tester.tap(find.bySemanticsLabel('Bild'), warnIfMissed: false);
    expect(calls, isEmpty);
    handle.dispose();
  });
}
