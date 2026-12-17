import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';
import '../providers/phone_alerts_provider.dart';
import 'app_card.dart';
import 'icon_tile.dart';

/// Keeps the phone's reminders up to date, and opens the right page when one
/// of them is tapped.
class PhoneAlertsGate extends ConsumerStatefulWidget {
  const PhoneAlertsGate({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<PhoneAlertsGate> createState() => _PhoneAlertsGateState();
}

class _PhoneAlertsGateState extends ConsumerState<PhoneAlertsGate> {
  VoidCallback? _waiting;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final route = await ref
            .read(phoneNotifierProvider)
            .listen((route) => widget.router.push(route));
        if (route != null && mounted) _afterStart(route);
      } catch (_) {
        // A notification must never be what stops the app from opening.
      }
    });
  }

  /// The splash replaces the whole stack with /home when it ends, so a page
  /// pushed before that would vanish.
  void _afterStart(String route) {
    final delegate = widget.router.routerDelegate;
    void check() {
      if (delegate.currentConfiguration.uri.path != '/home') return;
      delegate.removeListener(check);
      _waiting = null;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => widget.router.push(route));
    }

    _waiting = check;
    delegate.addListener(check);
    check();
  }

  @override
  void dispose() {
    if (_waiting != null) {
      widget.router.routerDelegate.removeListener(_waiting!);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(phoneAlertSyncProvider);
    return widget.child;
  }
}

/// The switch. Not built where the phone cannot do it.
class PhoneAlertsTile extends ConsumerWidget {
  const PhoneAlertsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(phoneNotifierProvider).supported) {
      return Text(
        'באפליקציה לאנדרואיד אפשר לקבל את התזכורות לרכב גם כהתראה בטלפון.',
        style: context.text.caption,
      );
    }
    final on = ref.watch(phoneAlertsProvider);
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Row(
        children: [
          const IconTile(icon: Icons.notifications_active_outlined, size: 40),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('התראות בטלפון',
                    style: AppText.body.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: AppSpace.xxs),
                Text(
                  on
                      ? 'פועל. נזכיר על טסט, ביטוח וטיפולים גם כשהאפליקציה '
                          'סגורה.'
                      : 'תזכורת על טסט, ביטוח וטיפולים, גם כשהאפליקציה סגורה.',
                  style: context.text.caption,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Switch(
            value: on,
            onChanged: (v) async {
              final messenger = ScaffoldMessenger.of(context);
              if (await ref.read(phoneAlertsProvider.notifier).set(v)) return;
              messenger.showSnackBar(const SnackBar(
                content: Text('ההתראות חסומות. אפשר לאשר אותן בהגדרות הטלפון, '
                    'תחת BonnetCheck.'),
              ));
            },
          ),
        ],
      ),
    );
  }
}
