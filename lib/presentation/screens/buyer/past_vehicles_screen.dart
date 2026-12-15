import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../data/models/ownership_transfer.dart';
import '../../../data/models/past_vehicle.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/garage/flow_parts.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/plate_text.dart';
import '../../widgets/skeleton.dart';

/// Cars the user handed on, and the handovers still waiting for a buyer.
///
/// Read-only and frozen once the buyer has the car. Before that it is the one
/// place a seller can find their handover code again: the sell screen shows it
/// once, and a seller who left that screen used to have no way back to it —
/// the listing was already down, so "סמנו כנמכר" was gone too.
class PastVehiclesScreen extends ConsumerWidget {
  const PastVehiclesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pastAsync = ref.watch(pastVehiclesProvider);

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('רכבים שהיו בבעלותי'),
      ),
      body: SafeArea(
        child: pastAsync.when(
          loading: () => ListView(
            padding: const EdgeInsets.all(AppSpace.lg),
            children: const [
              Skeleton(
                  width: double.infinity, height: 150, radius: AppRadius.xl),
              SizedBox(height: AppSpace.md),
              Skeleton(
                  width: double.infinity, height: 150, radius: AppRadius.xl),
            ],
          ),
          error: (_, __) => ErrorRetry(
            message: 'לא הצלחנו לטעון את הרשימה',
            onRetry: () => ref.invalidate(pastVehiclesProvider),
          ),
          data: (past) => past.isEmpty
              ? const FlowMessage(
                  icon: Icons.history,
                  title: 'עוד לא מסרתם רכב',
                  body: 'רכב שתמסרו לקונה דרך BonnetCheck יופיע כאן, יחד עם '
                      'מה שתיעדתם עליו.',
                )
              : ListView(
                  padding: const EdgeInsets.all(AppSpace.lg),
                  children: [
                    for (final v in past) ...[
                      _PastCard(vehicle: v),
                      const SizedBox(height: AppSpace.md),
                    ],
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      'אחרי שהקונה מקבל את הרכב, התיק שייך לו ואינו נגיש '
                      'לכם. כאן נשאר מה שתיעדתם עד יום המסירה.',
                      style: context.text.caption,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _PastCard extends ConsumerWidget {
  const _PastCard({required this.vehicle});

  final PastVehicle vehicle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final months = vehicle.ownedMonths;
    final code = vehicle.handoverCode;
    // Asked, not assumed: only the transfer itself knows whether the buyer
    // has spent the code. A keepsake from before codes were kept has none,
    // and says nothing about it.
    final transfer =
        code == null ? null : ref.watch(handoverStatusProvider(code));
    final t = transfer?.valueOrNull;
    final waiting = t != null && t.isClaimable;
    final lapsed =
        transfer is AsyncData && (t == null || t.isExpired) && !_claimed(t);

    final services = vehicle.servicesLogged;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.directions_car_rounded, size: 44),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vehicle.title.isEmpty ? 'רכב' : vehicle.title,
                      style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
                    ),
                    PlateText(vehicle.plate),
                  ],
                ),
              ),
              if (t != null) _StatusPill(waiting: waiting, claimed: _claimed(t)),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          FlowFact(
            icon: Icons.build_outlined,
            text: services == 0
                ? 'לא תועדו טיפולים'
                : services == 1
                    ? 'טיפול אחד תועד'
                    : '$services טיפולים תועדו',
          ),
          FlowFact(
            icon: Icons.swap_horiz,
            text: 'קוד המסירה נוצר ב-${_date(vehicle.soldAt)}'
                '${months == null || months <= 0 ? '' : months == 1 ? ' · אחרי חודש בבעלותכם' : ' · אחרי $months חודשים בבעלותכם'}',
          ),
          if (waiting) ...[
            const SizedBox(height: AppSpace.sm),
            _CodeRow(code: t.claimCode, until: t.expiresAt),
          ],
          if (lapsed) ...[
            const SizedBox(height: AppSpace.sm),
            Container(
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(
                color: context.colors.warnBg,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'הקוד פג לפני שהקונה הזין אותו, ולכן הרכב עדיין רשום '
                    'אצלכם ב"הרכב שלי".',
                    style: AppText.bodySm.copyWith(
                      color: context.colors.warnText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  OutlinedButton(
                    onPressed: () =>
                        context.push('/vehicle/${vehicle.id}/sell'),
                    child: const Text('צרו קוד חדש'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static bool _claimed(OwnershipTransfer? t) =>
      t?.status == TransferStatus.claimed;
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.waiting, required this.claimed});

  final bool waiting;
  final bool claimed;

  @override
  Widget build(BuildContext context) {
    if (!waiting && !claimed) return const SizedBox.shrink();
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm, vertical: AppSpace.xxs),
      decoration: BoxDecoration(
        color: claimed ? c.tealLight : c.warnBg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        claimed ? 'נמסר' : 'ממתין לקונה',
        style: context.text.micro.copyWith(
          color: claimed ? c.tealText : c.warnText,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _CodeRow extends StatelessWidget {
  const _CodeRow({required this.code, required this.until});

  final String code;
  final DateTime until;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: c.tealFill,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('קוד המסירה · תקף עד ${_date(until)}',
                    style: AppText.bodySm.copyWith(color: c.onBrand)),
                const SizedBox(height: AppSpace.xxs),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    code,
                    style: AppText.display.copyWith(
                      color: c.onBrand,
                      letterSpacing: 6,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'העתיקו את הקוד',
            color: c.onBrand,
            icon: const Icon(Icons.copy),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('הקוד הועתק')),
              );
            },
          ),
        ],
      ),
    );
  }
}

String _date(DateTime d) => '${d.day}/${d.month}/${d.year}';
