// lib/widgets/notifications/reminder_blocked_rows.dart
//
// "Notiser är avstängda i telefonen" and the way to the phone's settings.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/notifications/notification_permission_service.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

/// The rows that stand in for a reminder switch the phone has refused.
List<ButleryListRow> reminderBlockedRows(BuildContext context) => [
  ButleryListRow.note(label: context.l10n.reminderSystemOffRow),
  ButleryListRow(
    label: context.l10n.permOpenSettings,
    onTap: () => unawaited(_openPhoneSettings()),
  ),
];

Future<void> _openPhoneSettings() async {
  try {
    await ServiceLocator.get<NotificationPermissionService>()
        .openSystemSettings();
  } catch (_) {}
}
