/// The week as one A4 page: what "Dela som bild" shares.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/party_week_view.dart';
import 'package:butlery/widgets/menu/party/party_labels.dart';
import 'package:butlery/widgets/menu/calendar/week_range_label.dart';

/// A4 is 1:1.414; 400 logical points is about as wide as the phone the sheet
/// previews it on, so the type sizes read the same on paper as on the screen.
const Size kWeekShareImageSize = Size(400, 566);

/// 400 x 3 = 1200 px across, about 145 dpi on A4: sharp enough to print, small
/// enough (about 8 MB while it is encoded) for a phone.
const double kWeekShareImagePixelRatio = 3.0;

const String _wordmark = 'Butlery';

/// One day on the page. Holds names only: nobody's identity, headcount or
/// allergy line has a field here, so none of it can reach the image.
class WeekShareImageDay {
  const WeekShareImageDay({
    required this.day,
    required this.date,
    this.dinner,
    this.dinnerFromBox = false,
    this.lunch,
    this.other = const [],
    this.courses = const [],
  });

  final DayOfWeek day;
  final DateTime date;
  final String? dinner;
  final bool dinnerFromBox;
  final String? lunch;
  final List<String> other;

  /// A party's dishes beside the dinner (BUT-2546), in the order served.
  final List<({PartyCourse course, String title})> courses;

  bool get isEmpty =>
      dinner == null && lunch == null && other.isEmpty && courses.isEmpty;
}

class WeekShareImageData {
  const WeekShareImageData({required this.weekStart, required this.days});

  /// Reads the week the way the calendar does: a box at lunch or middag wins
  /// over a dish in the same cell, and a box without a dish is not shown.
  factory WeekShareImageData.fromPlan(
    WeeklyMenuPlan plan,
    DateTime weekStart, {
    required String Function(WeeklyMenuPlanEntry) entryTitle,
    required String? Function(DayOfWeek, MealSlot) boxTitle,
    bool showParty = false,
  }) {
    String? single(DayOfWeek day, MealSlot slot) {
      if (plan.hasBoxAt(day, slot)) return boxTitle(day, slot);
      final entry = plan.entryAt(day, slot);
      return entry == null ? null : entryTitle(entry);
    }

    return WeekShareImageData(
      weekStart: weekStart,
      days: [
        for (var i = 0; i < DayOfWeek.values.length; i++)
          () {
            final day = DayOfWeek.values[i];
            final boxTitleOvrigt = boxTitle(day, MealSlot.ovrigt);
            return WeekShareImageDay(
              day: day,
              date: DateTime(
                weekStart.year,
                weekStart.month,
                weekStart.day + i,
              ),
              dinner: single(day, MealSlot.middag),
              dinnerFromBox: plan.hasBoxAt(day, MealSlot.middag),
              lunch: single(day, MealSlot.lunch),
              courses: [
                if (partyShownOn(plan, day, on: showParty))
                  for (final e in plan.partyExtrasOn(day))
                    (course: e.course!, title: entryTitle(e)),
              ],
              other: [
                for (final e in ovrigtShownOn(plan, day, on: showParty))
                  entryTitle(e),
                ?boxTitleOvrigt,
              ],
            );
          }(),
      ],
    );
  }

  final DateTime weekStart;
  final List<WeekShareImageDay> days;
}

/// Always light and unaffected by the phone's text size: it is paper, not a
/// screen.
class WeekShareImage extends StatelessWidget {
  const WeekShareImage(this.data, {super.key});

  final WeekShareImageData data;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.lightTheme,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          platformBrightness: Brightness.light,
          textScaler: TextScaler.noScaling,
        ),
        child: Builder(builder: _page),
      ),
    );
  }

  Widget _page(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final innerWidth = kWeekShareImageSize.width - 2 * AppDimensions.space24;
    return SizedBox.fromSize(
      size: kWeekShareImageSize,
      // A Material gives the text the light theme's default style whatever
      // surrounds the picture, and no debug underline outside a Material.
      child: Material(
        color: cs.surface,
        child: Padding(
          padding: const EdgeInsets.all(AppDimensions.space24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.menuShareImageTitle(
                  IsoWeekUtils.isoWeekNumber(data.weekStart),
                  formatWeekRangeCompact(context, data.weekStart),
                ),
                style: AppTextStyles.headlineSmall.copyWith(
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: AppDimensions.space12),
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: innerWidth,
                      child: _days(context, cs),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  _wordmark,
                  style: AppTextStyles.labelLarge.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _days(BuildContext context, ColorScheme cs) {
    final l10n = context.l10n;
    final dish = AppTextStyles.cardTitle.copyWith(color: cs.onSurface);
    final meta = AppTextStyles.labelMedium.copyWith(
      color: cs.onSurfaceVariant,
    );
    Widget cell(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
      child: child,
    );
    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      columnWidths: const {
        0: IntrinsicColumnWidth(),
        1: FlexColumnWidth(),
      },
      border: TableBorder(
        horizontalInside: BorderSide(
          color: cs.outlineVariant,
          width: AppDimensions.borderWidthStandard,
        ),
      ),
      children: [
        for (final d in data.days)
          TableRow(
            children: [
              cell(
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: AppDimensions.space12,
                  ),
                  child: Text(
                    l10n.menuShareImageDay(d.day.name, d.date.day),
                    style: dish,
                  ),
                ),
              ),
              cell(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (d.isEmpty)
                      Text(
                        l10n.menuShareImageNothingPlanned,
                        style: dish.copyWith(color: cs.onSurfaceVariant),
                      ),
                    if (d.dinner != null)
                      Text.rich(
                        TextSpan(
                          text: d.dinner,
                          style: dish,
                          children: [
                            if (d.dinnerFromBox)
                              TextSpan(
                                text: ' ${l10n.menuShareImageLeftovers}',
                                style: meta,
                              ),
                          ],
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    for (final c in d.courses)
                      Text(
                        l10n.partyCourseLine(
                          courseLabel(l10n, c.course),
                          c.title,
                        ),
                        style: meta,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (d.lunch != null)
                      Text(
                        l10n.menuShareImageLunch(d.lunch!),
                        style: meta,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (d.other.isNotEmpty)
                      Text(
                        l10n.menuShareImageOther(d.other.join(', ')),
                        style: meta,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}
