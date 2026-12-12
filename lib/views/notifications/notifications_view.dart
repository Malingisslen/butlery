import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/widgets/common/layout/butlery_page.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/contextual_time_formatter.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/notification_history_entry.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/section_heading.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/viewmodels/notifications_viewmodel.dart';
import 'package:butlery/widgets/common/butlery_top_bar.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';

/// In-app notification inbox showing notification history.
class NotificationsView extends StatelessWidget {
  const NotificationsView({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => NotificationsViewModel()..loadHistory(),
      child: const _NotificationsContent(),
    );
  }
}

class _NotificationsContent extends StatefulWidget {
  const _NotificationsContent();

  @override
  State<_NotificationsContent> createState() => _NotificationsContentState();
}

class _NotificationsContentState extends State<_NotificationsContent> {
  // BUT-1080: long-press multi-select + bulk dismiss. Selection keys on the
  // entry doc id (what the dismiss primitive deletes by).
  bool _selectionMode = false;
  final Set<String> _selectedIds = {};

  void _enterSelection(String id) {
    setState(() {
      _selectionMode = true;
      _selectedIds.add(id);
    });
  }

  void _toggle(String id) {
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  void _cancelSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  // Class 1 (BUT-2225): the entries disappear at once, and the delete is
  // sent only when the snackbar closes without Ångra.
  void _dismissSelected(NotificationsViewModel vm) {
    if (_selectedIds.isEmpty) return;
    final hidden = vm.hideSelected(Set.of(_selectedIds));
    _cancelSelection();
    if (hidden.isEmpty) return;
    SnackBarUtils.showUndoDeferred(
      context,
      context.l10n.notificationsDismissed(hidden.length),
      onUndo: () => vm.undoDismiss(hidden),
      onCommit: () => vm.commitDismiss(hidden),
    );
  }

  /// Marks the entry read and routes to its target by reusing the exact same
  /// deep-link path an FCM tap takes ([NotificationService.onNotificationTapped]
  /// → NotificationDeepLinkRouter). Tolerant of legacy entries with no route —
  /// the router falls back to home in that case.
  void _handleEntryTap(
    NotificationsViewModel vm,
    NotificationHistoryEntry entry,
  ) {
    vm.markAsOpened(entry.notificationId);
    // entry.data values are dynamic — coerce defensively so a legacy non-String
    // id/route (e.g. an int) can't throw a TypeError on a routine tap.
    final route = (entry.data['route']?.toString()).orEmpty();
    final targetId = (entry.data['targetId'] ?? entry.data['id'])?.toString();
    NotificationService.onNotificationTapped?.call(route, <String, String?>{
      'id': targetId,
      // The stamped tag is what sends are counted under; `type` is only the
      // delivery strategy (immediate, batchable) for entries from before it.
      'notificationType':
          entry.data['notificationType']?.toString() ?? entry.type,
      'notificationId': entry.notificationId,
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<NotificationsViewModel>();

    final count = _selectedIds.length;
    // Same bar, other content while choosing: the count replaces the title and
    // the close action replaces the back arrow.
    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancelSelection();
      },
      child: ButleryPage.undersida(
        title: _selectionMode
            ? context.l10n.notificationsSelectedCount(count)
            : context.l10n.notificationsTitle,
        leading: _selectionMode
            ? ButleryCancelSelectionButton(onPressed: _cancelSelection)
            : null,
        actions: [
          if (!_selectionMode &&
              ButlerySelectButton.shownFor(vm.entries.length))
            ButlerySelectButton(
              onPressed: () => setState(() => _selectionMode = true),
            ),
          if (_selectionMode)
            AppIconButton(
              icon: ButleryIcons.trash2,
              semanticLabel: context.l10n.commonDismiss,
              onPressed: count > 0 ? () => _dismissSelected(vm) : null,
            ),
        ],
        body: _buildBody(context, vm),
      ),
    );
  }

  /// Entries are newest first, so a heading goes where the day class changes:
  /// today, then everything earlier.
  List<Object> _groupByDay(
    BuildContext context,
    List<NotificationHistoryEntry> entries,
  ) {
    final l10n = context.l10n;
    final now = clock.now();
    bool isToday(DateTime d) {
      final local = d.toLocal();
      return local.year == now.year &&
          local.month == now.month &&
          local.day == now.day;
    }

    final items = <Object>[];
    bool? lastToday;
    for (final e in entries) {
      final today = isToday(e.sentAt);
      if (today != lastToday) {
        items.add(today ? l10n.dateToday : l10n.notificationsEarlier);
        lastToday = today;
      }
      items.add(e);
    }
    return items;
  }

  /// One row; a swipe to the left takes it away with Ångra, as the bulk
  /// dismissal does (class 1, BUT-954).
  Widget _buildSwipeRow(
    BuildContext context,
    NotificationsViewModel vm,
    NotificationHistoryEntry entry,
  ) {
    final tile = _NotificationTile(
      entry: entry,
      isSelectionMode: _selectionMode,
      isSelected: _selectedIds.contains(entry.id),
      onTap: _selectionMode
          ? () => _toggle(entry.id)
          : () => _handleEntryTap(vm, entry),
      onLongPress: _selectionMode ? null : () => _enterSelection(entry.id),
    );
    if (_selectionMode) return tile;
    final cs = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey('dismiss-${entry.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: cs.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space24),
        child: Text(
          context.l10n.notificationsSwipeRemove,
          style: AppTextStyles.bodyBold.copyWith(color: cs.onError),
        ),
      ),
      onDismissed: (_) {
        final hidden = vm.hideSelected({entry.id});
        if (hidden.isEmpty) return;
        // The State's context: the row's own is gone once it is hidden.
        SnackBarUtils.showUndoDeferred(
          this.context,
          this.context.l10n.notificationsDismissed(hidden.length),
          onUndo: () => vm.undoDismiss(hidden),
          onCommit: () => vm.commitDismiss(hidden),
        );
      },
      child: tile,
    );
  }

  Widget _buildBody(BuildContext context, NotificationsViewModel vm) {
    if (vm.isLoading && vm.entries.isEmpty) {
      return StateWidget.loading(message: context.l10n.loadingNotifications);
    }

    if (vm.hasError && vm.entries.isEmpty) {
      return StateWidget.error(
        message: vm.error ?? context.l10n.notificationsErrorLoad,
        onAction: vm.refresh,
      );
    }

    if (vm.isEmpty) {
      // BUT-986: branded peaPod illustration; title comes from the variant.
      return StateWidget.noNotifications();
    }

    final items = _groupByDay(context, vm.entries);
    return RefreshIndicator(
      onRefresh: vm.refresh,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollEndNotification &&
              notification.metrics.extentAfter < 200) {
            vm.loadMore();
          }
          return false;
        },
        child: ListView.builder(
          padding: const EdgeInsets.only(bottom: AppDimensions.space24),
          // The band first, then the day headings and one row per entry, and
          // the next page's plate line while it loads.
          itemCount: 1 + items.length + (vm.isLoadingMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == 0) return _MarkAllReadBand(vm: vm);
            final itemIndex = index - 1;
            if (itemIndex >= items.length) {
              // Loading the next page: the plate line with what is fetched.
              return Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Center(
                  child: PlateLineMessage(
                    message: context.l10n.loadingNotifications,
                  ),
                ),
              );
            }
            final item = items[itemIndex];
            if (item is String) return _DayHeading(item);
            final entry = item as NotificationHistoryEntry;
            return Column(
              key: ValueKey(entry.id),
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildSwipeRow(context, vm, entry),
                const ButleryDivider(spacing: 1),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "Markera alla lästa" with the count of unread, on the green band above
/// the list. Without anything unread it reads as information, not a control.
class _MarkAllReadBand extends StatelessWidget {
  const _MarkAllReadBand({required this.vm});

  final NotificationsViewModel vm;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final unread = vm.entries.where((e) => !e.opened).length;
    final hasUnread = unread > 0;
    final color = hasUnread ? cs.onSurface : cs.onSurfaceVariant;
    return Semantics(
      button: true,
      enabled: hasUnread,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: hasUnread ? vm.markAllAsOpened : null,
          child: TintedNote.band(
            child: Row(
              children: [
                ExcludeSemantics(
                  child: ButleryIcon(
                    ButleryIcons.listCheck,
                    color: color,
                    size: AppDimensions.iconSizeS,
                  ),
                ),
                const SizedBox(width: AppDimensions.space12),
                Expanded(
                  child: Text(
                    l10n.notificationsMarkAllReadShort,
                    style: AppTextStyles.bodyBold.copyWith(color: color),
                  ),
                ),
                Text(
                  l10n.notificationsUnreadCount(unread),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "I dag" / "Tidigare" above the rows of that day.
class _DayHeading extends StatelessWidget {
  const _DayHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: ButleryPageBody.margin(
        context,
        top: AppDimensions.space16,
      ).copyWith(bottom: AppDimensions.space4),
      child: SectionHeading(text, tone: SectionHeadingTone.emphasis),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final NotificationHistoryEntry entry;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _NotificationTile({
    required this.entry,
    required this.onTap,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    final chosen = isSelectionMode && isSelected;
    return ButleryItemRow(
      selected: chosen,
      edge: chosen ? ButleryItemRowEdge.selected : ButleryItemRowEdge.none,
      emphasised: !entry.opened,
      leading: isSelectionMode
          ? ButleryIcon(
              isSelected ? ButleryIcons.circleCheck : ButleryIcons.circle,
              color: isSelected ? cs.onSurface : cs.outline,
              size: AppDimensions.iconSizeM,
            )
          : ButleryIcon(
              notificationCategoryIcon(entry.category),
              color: entry.opened ? cs.onSurfaceVariant : cs.onSurface,
              size: AppDimensions.iconSizeM,
            ),
      title: entry.displayTitle,
      subtitleWidget: entry.displayBody.isNotEmpty
          ? Text(
              entry.displayBody,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            )
          : null,
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            ContextualTimeFormatter.compact(entry.sentAt),
            style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
          ),
          if (!entry.opened) ...[
            const SizedBox(height: AppDimensions.space4),
            ExcludeSemantics(
              child: Container(
                key: const ValueKey('notification-unread-dot'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: AppModeColors.actionPrimary(cs.brightness),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ],
      ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// The stored categories are the [NotificationCategory] names.
@visibleForTesting
IconData notificationCategoryIcon(String category) {
  switch (category) {
    case 'friends':
    case 'social':
    case 'collaboration':
      return ButleryIcons.users;
    case 'recipes':
      return ButleryIcons.utensils;
    case 'shopping':
      return ButleryIcons.shoppingCart;
    case 'messaging':
      return ButleryIcons.messageSquare;
    case 'system':
      return ButleryIcons.info;
    default:
      return ButleryIcons.bell;
  }
}
