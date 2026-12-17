import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../data/models/car_model.dart';
import '../../../data/models/ownership_transfer.dart';
import '../../../data/models/vehicle.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/error_note.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/garage/flow_parts.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/primary_button_widget.dart';

/// Closing a sale: the seller either hands the passport to a BonnetCheck buyer
/// or just takes the listing down.
///
/// The seller does the whole write, including marking the listing sold. The
/// buyer cannot touch someone else's listing, and a batch that contains one
/// refused write fails entirely — so putting it on the buyer's side would mean
/// the handover silently never completes.
class SellVehicleScreen extends ConsumerStatefulWidget {
  const SellVehicleScreen({super.key, required this.vehicleId});

  final String vehicleId;

  @override
  ConsumerState<SellVehicleScreen> createState() => _SellVehicleScreenState();
}

class _SellVehicleScreenState extends ConsumerState<SellVehicleScreen> {
  String? _code;
  String? _error;
  bool _working = false;

  /// Held once the code exists, so a reload of the vehicle — which the
  /// handover itself triggers — cannot replace the code with a spinner.
  Vehicle? _soldVehicle;

  Future<void> _handOver(Vehicle vehicle) async {
    if (!await _confirmHandOver(vehicle)) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final gov = vehicle.govSnapshot ?? const {};
      final title = '${gov['make'] ?? ''} ${gov['model'] ?? ''}'.trim();
      final code = await ref.read(transferActionsProvider).createFor(
            vehicle,
            vehicleTitle: title,
          );
      if (mounted) {
        setState(() {
          _code = code;
          _soldVehicle = vehicle;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            e is StateError ? e.message : 'לא הצלחנו ליצור קוד מסירה. נסו שוב');
      }
    }
    if (mounted) setState(() => _working = false);
  }

  /// Said before, not after: creating the code takes the listing down and
  /// deletes the owner's private papers from the passport, and neither comes
  /// back.
  Future<bool> _confirmHandOver(Vehicle vehicle) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ליצור קוד מסירה?'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Bullet('המודעה תסומן כנמכרה ותרד מהאתר.'),
            _Bullet('רשומות הטיפול והתזכורות יעברו לקונה כשיזין את הקוד.'),
            _Bullet('המסמכים, ההוצאות וצילומי החשבוניות יימחקו מהתיק עכשיו, '
                'כדי שלא יגיעו לקונה. אי אפשר לשחזר אותם — אם אתם צריכים '
                'משהו מהם, שמרו אותו קודם.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('עוד לא'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('צרו קוד'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _closeOnly(Vehicle vehicle) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('להסיר את המודעה?'),
        content: const Text(
            'המודעה תסומן כנמכרה ותרד מהאתר. הרכב והתיק יישארו אצלכם.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('ביטול'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('הסירו'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await ref
          .read(transferActionsProvider)
          .closeWithoutTransfer(vehicle, CarStatus.sold);
      if (mounted) popOrHome(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _working = false;
          _error = 'לא הצלחנו לעדכן את המודעה. נסו שוב';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    final sold = _soldVehicle;
    final Widget body;
    if (code != null && sold != null) {
      body = _CodeView(code: code, vehicle: sold);
    } else {
      final vehicleAsync = ref.watch(vehicleProvider(widget.vehicleId));
      body = vehicleAsync.when(
        loading: () => const FlowLoading(),
        error: (_, __) => ErrorRetry(
          message: 'לא הצלחנו לטעון את הרכב',
          onRetry: () => ref.invalidate(vehicleProvider(widget.vehicleId)),
        ),
        data: (vehicle) => vehicle == null
            ? const FlowMessage(
                icon: Icons.search_off,
                title: 'הרכב לא נמצא',
                body: 'ייתכן שהוא כבר הועבר לבעלים אחרים.',
              )
            : _choices(vehicle),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('סימון כנמכר'),
      ),
      body: SafeArea(child: body),
    );
  }

  Widget _choices(Vehicle vehicle) {
    final services = vehicle.serviceCount;
    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        Text('למי מכרתם את הרכב?',
            style: AppText.h2.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: AppSpace.xs),
        Text(
          'אם הקונה משתמש ב-BonnetCheck, אפשר להעביר אליו את התיק עם '
          'הטיפולים שתיעדתם.',
          style: context.text.bodyMuted,
        ),
        const SizedBox(height: AppSpace.xl),
        _Choice(
          icon: Icons.swap_horiz,
          title: 'לקונה שמשתמש באפליקציה',
          body: services == 0
              ? 'ניצור קוד מסירה שתמסרו לו.'
              : services == 1
                  ? 'ניצור קוד מסירה שתמסרו לו. רשומת טיפול אחת תעבור איתו.'
                  : 'ניצור קוד מסירה שתמסרו לו. $services רשומות טיפול '
                      'יעברו איתו.',
          onTap: _working ? null : () => _handOver(vehicle),
        ),
        // Only when there is a listing to take down. The card used to be
        // drawn for an unlisted car too, and did nothing when tapped.
        if (vehicle.activeCarId != null) ...[
          const SizedBox(height: AppSpace.md),
          _Choice(
            icon: Icons.storefront_outlined,
            tone: IconTileTone.neutral,
            title: 'מכרתי מחוץ לאפליקציה',
            body: 'נסיר את המודעה. הרכב והתיק יישארו אצלכם.',
            onTap: _working ? null : () => _closeOnly(vehicle),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpace.lg),
          ErrorNote(message: _error!),
        ],
        if (_working) ...[
          const SizedBox(height: AppSpace.xl),
          const Center(child: CircularProgressIndicator()),
        ],
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
    this.tone = IconTileTone.brand,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onTap;
  final IconTileTone tone;

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        child: Row(
          children: [
            IconTile(icon: icon, tone: tone, size: 44),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style:
                          AppText.title.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: AppSpace.xxs),
                  Text(body, style: context.text.bodySmMuted),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Icon(Icons.chevron_right, color: context.colors.textSubtle),
          ],
        ),
      );
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('•  '),
            Expanded(child: Text(text, style: AppText.bodySm)),
          ],
        ),
      );
}

class _CodeView extends StatelessWidget {
  const _CodeView({required this.code, required this.vehicle});

  final String code;
  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final services = vehicle.serviceCount;

    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        Text('מסרו לקונה את הקוד',
            style: AppText.h2.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: AppSpace.xs),
        Text(
          'הקונה פותח את "הרכב שלי", בוחר "קניתי רכב דרך BonnetCheck" '
          'ומקליד את הקוד.',
          style: context.text.bodyMuted,
        ),
        const SizedBox(height: AppSpace.xl),
        Container(
          padding: const EdgeInsets.symmetric(
              vertical: AppSpace.xl, horizontal: AppSpace.lg),
          decoration: BoxDecoration(
            color: c.tealFill,
            borderRadius: BorderRadius.circular(AppRadius.xxl),
          ),
          child: Column(
            children: [
              // LTR: a Latin code inside an RTL page reverses without this,
              // and a code read out backwards is a code that never works.
              Directionality(
                textDirection: TextDirection.ltr,
                child: SelectableText(
                  code,
                  textAlign: TextAlign.center,
                  style: AppText.display.copyWith(
                    fontSize: 40,
                    letterSpacing: 8,
                    color: c.onBrand,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.onBrand,
                  side: BorderSide(color: c.onBrand.withValues(alpha: 0.6)),
                ),
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('העתיקו'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('הקוד הועתק')),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        FlowFact(
          icon: Icons.schedule,
          text: 'הקוד תקף ${OwnershipTransfer.validFor.inDays} יום. '
              'שמרו אותו עכשיו — אחרי שתצאו מהמסך הוא לא יוצג שוב.',
        ),
        FlowFact(
          icon: Icons.history,
          text: services == 0
              ? 'אין רשומות טיפול שיעברו לקונה.'
              : services == 1
                  ? 'רשומת טיפול אחת תעבור לקונה.'
                  : '$services רשומות טיפול יעברו לקונה.',
        ),
        const FlowFact(
          icon: Icons.lock_outline,
          text: 'המסמכים, ההוצאות וצילומי החשבוניות נמחקו מהתיק ולא יעברו.',
        ),
        const SizedBox(height: AppSpace.xl),
        PrimaryButton(label: 'סיימתי', onPressed: () => context.go('/garage')),
      ],
    );
  }
}
