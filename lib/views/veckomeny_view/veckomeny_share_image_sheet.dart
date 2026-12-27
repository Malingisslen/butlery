/// "Dela som bild": the sheet that previews the week as a page and hands it
/// to the phone's share menu.
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:share_plus/share_plus.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/cards/styled_card.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';
import 'package:butlery/widgets/menu/calendar/week_range_label.dart';
import 'package:butlery/widgets/menu/week_share_image.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

Future<void> showVeckomenyShareImageSheet(
  BuildContext context,
  WeeklyMenuPlanViewModel planVm,
) {
  final plan = planVm.plan;
  if (plan == null) return Future.value();
  final data = WeekShareImageData.fromPlan(
    plan,
    planVm.currentWeekStart,
    entryTitle: planVm.entryTitle,
    showParty: partyDinnerEnabled(),
    boxTitle: planVm.boxTitle,
  );
  return showButlerySheet<void>(
    context: context,
    builder: (_) => _VeckomenyShareImageSheet(data: data),
  );
}

class _VeckomenyShareImageSheet extends StatefulWidget {
  const _VeckomenyShareImageSheet({required this.data});

  final WeekShareImageData data;

  @override
  State<_VeckomenyShareImageSheet> createState() =>
      _VeckomenyShareImageSheetState();
}

class _VeckomenyShareImageSheetState extends State<_VeckomenyShareImageSheet> {
  final GlobalKey _imageKey = GlobalKey();
  final GlobalKey _buttonKey = GlobalKey();
  bool _busy = false;

  Future<Uint8List> _capturePng() async {
    final boundary =
        _imageKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    // Only a boundary that has not painted yet cannot be captured.
    if (kDebugMode && boundary.debugNeedsPaint) {
      await SchedulerBinding.instance.endOfFrame;
    }
    final image = await boundary.toImage(pixelRatio: kWeekShareImagePixelRatio);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Rect? _buttonRect() {
    final box = _buttonKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    final l10n = context.l10n;
    final week = IsoWeekUtils.isoWeekNumber(widget.data.weekStart);
    final subject = l10n.menuShareImageTitle(
      week,
      formatWeekRangeCompact(context, widget.data.weekStart),
    );
    final fileName = l10n.menuShareImageFileName(week);
    final origin = _buttonRect();
    var close = false;
    try {
      final png = await _capturePng();
      final result = await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: fileName)],
          fileNameOverrides: [fileName],
          subject: subject,
          sharePositionOrigin: origin,
        ),
      );
      close = result.status != ShareResultStatus.dismissed;
    } catch (_) {
      if (mounted) {
        SnackBarUtils.showFailure(context, what: l10n.menuShareImageFailed);
      }
    }
    if (!mounted) return;
    if (close) {
      Navigator.of(context).pop();
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ButlerySheetHeader(title: l10n.menuShareAsImage),
          ButlerySheetBody(
            top: AppDimensions.space24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  kIsWeb ? l10n.menuShareImageBodyWeb : l10n.menuShareImageBody,
                ),
                const SizedBox(height: AppDimensions.space16),
                Center(
                  child: FractionallySizedBox(
                    widthFactor: 0.7,
                    child: AspectRatio(
                      aspectRatio:
                          kWeekShareImageSize.width /
                          kWeekShareImageSize.height,
                      child: StyledCard(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppDimensions.radiusCard,
                          ),
                          child: FittedBox(
                            fit: BoxFit.contain,
                            child: RepaintBoundary(
                              key: _imageKey,
                              child: WeekShareImage(widget.data),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppDimensions.space16),
                KeyedSubtree(
                  key: _buttonKey,
                  child: FormButton(
                    label: l10n.commonShare,
                    expand: true,
                    busy: _busy,
                    onPressed: _busy ? null : () => _share(),
                  ),
                ),
                const SizedBox(height: AppDimensions.space8),
                ActionButtons.textButton(
                  context,
                  label: l10n.commonCancel,
                  isExpanded: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
