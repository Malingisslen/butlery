part of 'multi_recipe_splitter.dart';

extension _LayoutRecipeBlocks on MultiRecipeSplitter {
  /// The layout path, or null when it declines — and it declines often, on
  /// purpose. Null means "the text rules get their normal turn", never "this
  /// page has one recipe".
  List<String>? _splitByLayout(String input, DocumentLayout? layout) {
    if (layout == null) return null;
    // The precondition, and only half of one: it catches a ROW-COUNT mismatch.
    // A different string with the same row count still passes, still yields
    // confident line numbers, and still addresses the wrong rows. The other
    // half is that text and geometry are one object on `OCRResult`, cached
    // whole under one image-hash key — landed 2026-08-07, not owed.
    if (!layout.matchesLineCountOf(input)) return null;

    final flat = HeadingDetector.headingLinesForDocument(layout);
    // Null is "cannot judge" (a page with no measurable baseline); empty is
    // "judged, found none". Both go to the text rules, but only the first is
    // an absence of evidence.
    if (flat == null || flat.length < 2) return null;

    final starts = <int>[];
    for (final i in flat) {
      final row = layout.textLineIndex(i);
      if (row == null) return null;
      starts.add(row);
    }

    final rawLines = input.split('\n');
    final blocks = <String>[];
    // The text row each surviving block opens on, so the cap below can be
    // counted where it is justified — per page.
    final blockStarts = <int>[];
    // Everything before the first heading belongs to no block at all. Usually a
    // folio and a running header; occasionally a whole recipe whose title the
    // detector refused, which is why it is counted rather than assumed small.
    var discarded = rawLines.sublist(0, starts.first).join('\n').trim().length;

    for (var i = 0; i < starts.length; i++) {
      final end = i + 1 < starts.length ? starts[i + 1] : rawLines.length;
      // Belt and braces: `starts` is strictly increasing (the detector emits
      // ascending indices and `textLineIndex` is monotonic) and the row-count
      // gate bounds the last index, so neither half can fire today.
      if (starts[i] >= end || end > rawLines.length) return null;
      final block = rawLines.sublist(starts[i], end).join('\n').trim();
      // Trimmed per line, as every other caller of `_isInstructional` is:
      // `instructionScore` matches its verb with `startsWith`, so one leading
      // space costs the +3 the verb is worth and can drop the line below the
      // gate on its own.
      if (block.length < MultiRecipeSplitter._minLayoutBlockChars ||
          !block.split('\n').any((l) => _isInstructional(l.trim()))) {
        discarded += block.length;
        continue;
      }
      blocks.add(block);
      blockStarts.add(starts[i]);
    }

    // The discard budget. A dropped block's text is gone from the import
    // entirely, and `batch_import_preview` pre-ticks what it is handed with no
    // way to notice the absence — so page furniture may vanish, but never a
    // recipe's worth of page.
    if (discarded >= MultiRecipeSplitter._minLayoutBlockChars) return null;

    if (blocks.length < 2) return null;

    // Counted PER PAGE, not as a document total scaled by the page count. Those
    // are not the same rule: a total of 16 over two pages passes a scaled cap
    // even when all 16 sit on page one, which is exactly the "nine recipes on
    // one page is noise" case the cap exists to catch.
    final offsets = layout.lineOffsets;
    // Unreachable, like the bounds guard above: `matchesLineCountOf` already
    // refused an incomplete document, which is the only way this is null.
    if (offsets == null) return null;
    final perPage = List<int>.filled(offsets.length, 0);
    for (final row in blockStarts) {
      var page = 0;
      for (var p = 0; p < offsets.length; p++) {
        if (offsets[p] <= row) page = p;
      }
      perPage[page]++;
    }
    if (perPage.any((n) => n > MultiRecipeSplitter._maxLayoutBlocksPerPage)) {
      return null;
    }

    return blocks;
  }
}
