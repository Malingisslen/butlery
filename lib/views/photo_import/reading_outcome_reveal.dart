// lib/views/photo_import/reading_outcome_reveal.dart

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/viewmodels/photo_import_viewmodel.dart';

/// Where on the photo import an answer to a reading can be drawn.
enum ReadingOutcome { aiOffer, error, result }

/// Scrolls the answer to a finished reading into view. It is drawn under the
/// photo and its settings, so on a phone it otherwise arrives unseen.
class ReadingOutcomeReveal {
  final GlobalKey _anchorKey = GlobalKey();
  bool _wasReading = false;

  /// Marks [slot] as the place to scroll to, if it holds the topmost answer.
  Widget anchor(PhotoImportViewModel viewModel, ReadingOutcome slot) =>
      _topmost(viewModel) == slot
      ? SizedBox(key: _anchorKey)
      : const SizedBox.shrink();

  ReadingOutcome? _topmost(PhotoImportViewModel viewModel) {
    if (viewModel.aiOffer != null) return ReadingOutcome.aiOffer;
    if (viewModel.hasError) return ReadingOutcome.error;
    if (viewModel.hasOcrResult) return ReadingOutcome.result;
    return null;
  }

  /// Call on every view model change.
  void follow(PhotoImportViewModel viewModel) {
    final ended = _wasReading && !viewModel.isProcessing;
    _wasReading = viewModel.isProcessing;
    if (!ended) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _anchorKey.currentContext;
      if (target == null || !target.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          target,
          duration: AppMotion.micro.respectingMotion(target),
          curve: AppMotion.curve,
        ),
      );
    });
  }
}
