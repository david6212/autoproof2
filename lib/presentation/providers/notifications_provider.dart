import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/money_formatter.dart';

import 'alert_prefs_provider.dart';
import 'cars_provider.dart';
import 'chat_provider.dart';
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
      final reminders =
          ref.watch(vehicleRemindersProvider(v.id)).valueOrNull ?? const [];
      for (final r in reminders.where((r) => r.isDueSoon)) {
        final days = r.daysUntilDue ?? 0;
        final when = r.isOverdue
            ? (days.abs() == 1
                ? 'עבר התאריך ביום אחד'
                : 'עבר התאריך ב-${days.abs()} ימים')
            : days == 0
                ? 'היום'
                : days == 1
                    ? 'מחר'
                    : 'בעוד $days ימים';
        (r.isOverdue ? urgent : soon).add(Notice(
          kind: AlertKind.reminders,
          icon: r.isOverdue ? Icons.event_busy : Icons.schedule,
          tone: r.isOverdue ? NoticeTone.bad : NoticeTone.warn,
          title: '${r.title} · $when',
          body: car,
          route: '/vehicle/${v.id}',
        ));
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
