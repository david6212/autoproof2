import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/maintenance/maintenance_planner.dart';
import '../../core/maintenance/maintenance_text.dart';
import '../../core/maintenance/odometer_estimate.dart';
import '../../core/utils/money_formatter.dart';

import 'alert_prefs_provider.dart';
import 'cars_provider.dart';
import 'chat_provider.dart';
import 'maintenance_provider.dart';
import 'vehicle_provider.dart';

/// How a notice reads: something to act on, something that went wrong, or
/// plain news.
enum NoticeTone { info, warn, bad }

/// One thing the notifications screen has to say.
class Notice {
  const Notice({
    required this.kind,
    required this.icon,
    required this.title,
    required this.body,
    required this.route,
    this.tone = NoticeTone.info,
    this.at,
  });

  final AlertKind kind;
  final IconData icon;
  final String title;
  final String body;

  /// Where tapping it goes.
  final String route;
  final NoticeTone tone;

  /// When it happened, for news that has a moment (a message). Dates that are
  /// coming up say so in [body] instead.
  final DateTime? at;
}

/// Everything the four alert switches are about, in one list.
///
/// **The screen used to show unread messages and nothing else**, under four
/// switches of which three changed nothing on it: a reader with a test overdue
/// and an open recall opened the bell and read "אין התראות חדשות". Each item
/// here comes from data the app already holds — the same reminders the garage
/// card shows, the recall count the daily check stored, the drops the saved
/// list marks — and each is gated by its own switch.
///
/// Ordered by what costs the reader most to miss: overdue and recalls first,
/// then what is coming up, then messages and prices.
final noticesProvider = Provider<List<Notice>>((ref) {
  bool on(AlertKind k) => ref.watch(alertEnabledProvider(k));
  final urgent = <Notice>[];
  final soon = <Notice>[];
  final news = <Notice>[];

  final vehicles = ref.watch(myVehiclesProvider).valueOrNull ?? const [];
  for (final v in vehicles) {
    final gov = v.govSnapshot ?? const {};
    final name = v.titleWith(
      [gov['make'], gov['model']]
          .where((x) => x != null && '$x'.trim().isNotEmpty)
          .join(' ')
          .trim(),
    );
    final car = name.isEmpty ? 'הרכב שלכם' : name;

    if (on(AlertKind.recalls) && v.openRecallCount > 0) {
      urgent.add(Notice(
        kind: AlertKind.recalls,
        icon: Icons.campaign_outlined,
        tone: NoticeTone.bad,
        title: v.openRecallCount == 1
            ? 'קריאת שירות פתוחה'
            : '${v.openRecallCount} קריאות שירות פתוחות',
        body: '$car · לפי מאגר משרד התחבורה. היצרן מבצע את התיקון ללא תשלום.',
        route: '/vehicle/${v.id}',
      ));
    }

    if (on(AlertKind.reminders)) {
      // One mileage reading per car, shared by its reminders and its
      // maintenance plan, so the two never quote different odometers.
      final plan = watchPlanFor(ref, v);
      final odo =
          plan?.odometer ?? OdometerEstimate.of(vehicle: v, now: DateTime.now());
      final kmToday = odo.kmToday;
      final reminders =
          ref.watch(vehicleRemindersProvider(v.id)).valueOrNull ?? const [];
      for (final r in reminders.where((r) => r.isDueSoonAt(kmToday))) {
        final overdue = r.isOverdueAt(kmToday);
        final when = MaintenanceText.reminderWhen(
          r,
          kmToday: kmToday,
          projected: odo.isProjected,
        );
        (overdue ? urgent : soon).add(Notice(
          kind: AlertKind.reminders,
          icon: overdue ? Icons.event_busy : Icons.schedule,
          tone: overdue ? NoticeTone.bad : NoticeTone.warn,
          title: '${r.title} · $when',
          body: car,
          route: '/vehicle/${v.id}',
        ));
      }

      // The maker's schedule, or the owner's booklet interval. Only lines
      // that are due soon or late reach the bell; the rest wait on the
      // vehicle page.
      if (plan != null) {
        for (final p in plan.pressing) {
          final overdue = p.status == DueStatus.overdue;
          (overdue ? urgent : soon).add(Notice(
            kind: AlertKind.reminders,
            icon: overdue ? Icons.build_circle_outlined : Icons.build_outlined,
            tone: overdue ? NoticeTone.bad : NoticeTone.warn,
            title: '${MaintenanceText.itemTitle(p.item)} · '
                '${MaintenanceText.planWhen(p, projected: plan.odometer.isProjected)}',
            body: '$car · ${p.item.fromOwner ? 'לפי המרווח שהזנתם מספר השירות' : plan.schedule.source.label}',
            route: '/vehicle/${v.id}',
          ));
        }
      }
    }
  }

  if (on(AlertKind.chatReplies)) {
    for (final chat in ref.watch(unreadChatsProvider)) {
      news.add(Notice(
        kind: AlertKind.chatReplies,
        icon: Icons.chat_bubble_outline,
        title: chat.carTitle.isEmpty ? 'הודעה חדשה' : chat.carTitle,
        body: chat.lastMessage,
        route: '/chat/${chat.id}',
        at: chat.lastMessageAt,
      ));
    }
  }

  if (on(AlertKind.priceDrops)) {
    final drops = ref.watch(priceDropsProvider).valueOrNull ?? const {};
    final saved = ref.watch(savedCarsProvider).valueOrNull ?? const [];
    for (final car in saved) {
      final drop = drops[car.id];
      if (drop == null || drop <= 0) continue;
      news.add(Notice(
        kind: AlertKind.priceDrops,
        icon: Icons.trending_down,
        title: '${car.make} ${car.model}'.trim(),
        body: 'המחיר ירד ב-${MoneyFormatter.format(drop)} מאז ששמרתם את הרכב',
        route: '/car/${car.id}',
      ));
    }
  }

  return [...urgent, ...soon, ...news];
});
