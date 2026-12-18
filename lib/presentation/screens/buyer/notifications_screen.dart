import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../providers/alert_prefs_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/notifications_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/common/collapsible_section.dart';
import '../../widgets/guest_prompt_view.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/phone_alerts.dart';

/// What needs the reader's attention: the four kinds of alert the app allows,
/// each under its own switch. See [noticesProvider].
///
/// Nothing is pushed here from a server: that needs the paid Firebase plan,
/// and chat messages wait for it. The dates of the owner's own car do reach a
/// closed app, because the phone holds them itself — see `PhoneAlertPlan`.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(authStateProvider).valueOrNull == null;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('התראות'),
      ),
      body: SafeArea(
        child: isGuest
            ? const GuestPromptView(
                icon: Icons.notifications_none,
                title: 'ההתראות שלכם',
                body: 'התחברו כדי לראות כאן תשובות ממוכרים, תזכורות לרכב '
                    'שלכם, קריאות שירות וירידות מחיר ברכבים ששמרתם.',
              )
            : const _Feed(),
      ),
    );
  }
}

class _Feed extends ConsumerWidget {
  const _Feed();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(noticesProvider);
    final allOff = ref.watch(alertPrefsProvider).isEmpty;

    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        if (allOff)
          const _Empty(
            icon: Icons.notifications_off_outlined,
            title: 'כל ההתראות כבויות',
            body: 'אפשר להפעיל אותן כאן למטה, אחת אחת. ההודעות עצמן ממתינות '
                'בלשונית הצ\'אטים, והתזכורות בתיק הרכב.',
          )
        else if (notices.isEmpty)
          const _Empty(
            icon: Icons.notifications_none,
            title: 'אין כרגע מה לעדכן',
            body: 'כאן יופיעו תשובות ממוכרים, תזכורות שמתקרבות, קריאות שירות '
                'פתוחות וירידות מחיר ברכבים ששמרתם.',
          )
        else
          for (final n in notices) ...[
            _NoticeTile(notice: n),
            const SizedBox(height: AppSpace.sm),
          ],
        const SizedBox(height: AppSpace.lg),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: const Icon(Icons.event_note_outlined, size: 18),
            label: const Text('כל התזכורות לרכב'),
            onPressed: () => context.push('/reminders'),
          ),
        ),
        const PhoneAlertsTile(),
        const SizedBox(height: AppSpace.sm),
        const _AlertSettings(),
      ],
    );
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.notice});

  final Notice notice;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = switch (notice.tone) {
      NoticeTone.bad => IconTileTone.danger,
      _ => IconTileTone.brand,
    };

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => context.push(notice.route),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: notice.icon, tone: tone, size: 40),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        notice.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodySm.copyWith(
                          fontWeight: FontWeight.w800,
                          color: notice.tone == NoticeTone.warn
                              ? c.warnText
                              : c.textPrimary,
                        ),
                      ),
                    ),
                    if (notice.at != null)
                      Text(_ago(notice.at!), style: context.text.micro),
                  ],
                ),
                const SizedBox(height: AppSpace.xxs),
                Text(
                  notice.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmMuted,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.xs),
          Icon(Icons.chevron_right, color: c.textSubtle),
        ],
      ),
    );
  }

  static String _ago(DateTime at) {
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 1) return 'עכשיו';
    if (d.inMinutes == 1) return 'לפני דקה';
    if (d.inHours < 1) return 'לפני ${d.inMinutes} דק\'';
    if (d.inHours == 1) return 'לפני שעה';
    if (d.inDays < 1) return 'לפני ${d.inHours} שעות';
    if (d.inDays == 1) return 'אתמול';
    if (d.inDays < 7) return 'לפני ${d.inDays} ימים';
    return DateFormat('d.M.yy').format(at);
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          children: [
            HeroIcon(icon: icon, size: 64),
            const SizedBox(height: AppSpace.lg),
            Text(title,
                textAlign: TextAlign.center,
                style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: AppSpace.xs),
            Text(body,
                textAlign: TextAlign.center, style: context.text.bodyMuted),
          ],
        ),
      );
}

/// A switch per alert, and what each one costs to turn off.
///
/// Folded away by default: it is settings on a screen that exists to show
/// news. Open, it is deliberately plain — four rows, no persuasion, and the
/// consequence spelled out under each label. A toggle whose effect is hidden
/// is not a choice, and nudging someone to leave alerts on would be the same
/// manipulation this list was drawn up to avoid.
class _AlertSettings extends ConsumerWidget {
  const _AlertSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(alertPrefsProvider);

    return CollapsibleSection(
      icon: Icons.tune,
      title: 'מה נציג לכם',
      summary: '${on.length} מתוך ${AlertKind.values.length} סוגי התראות פעילים',
      persistKey: 'alert_settings',
      child: Column(
        children: [
          for (final kind in AlertKind.values) ...[
            if (kind != AlertKind.values.first)
              Divider(height: AppSpace.lg, color: context.colors.cardBorder),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(kind.label,
                          style: AppText.bodySm
                              .copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: AppSpace.xxs),
                      Text(kind.cost, style: context.text.micro),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Switch(
                  value: on.contains(kind),
                  onChanged: (v) =>
                      ref.read(alertPrefsProvider.notifier).set(kind, v),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
