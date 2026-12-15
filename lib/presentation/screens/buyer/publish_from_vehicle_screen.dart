import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/constants/app_config.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/vehicle.dart';
import '../../providers/vehicle_provider.dart';
import '../../providers/vehicle_publish_provider.dart';
import '../../widgets/error_note.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/form_section.dart';
import '../../widgets/garage/flow_parts.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/listing_fields.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/service_timeline.dart';

/// Publishing a car straight out of its passport.
///
/// This is where the loop closes. The registry data and the history are
/// already known, so what is left is what only the seller can say: the price,
/// the odometer today, which hand they are, where the car is. The service
/// timeline goes with it, which is the payoff for years of logging.
class PublishFromVehicleScreen extends ConsumerStatefulWidget {
  const PublishFromVehicleScreen({super.key, required this.vehicleId});

  final String vehicleId;

  @override
  ConsumerState<PublishFromVehicleScreen> createState() =>
      _PublishFromVehicleScreenState();
}

class _PublishFromVehicleScreenState
    extends ConsumerState<PublishFromVehicleScreen> {
  final _price = TextEditingController();
  final _km = TextEditingController();
  final _reason = TextEditingController();
  final _description = TextEditingController();
  String? _area;
  int? _hand;

  /// The passport's own reading goes in once, when the car first arrives —
  /// after that the field is the seller's.
  bool _kmSeeded = false;

  String? _error;
  bool _publishing = false;

  @override
  void dispose() {
    _price.dispose();
    _km.dispose();
    _reason.dispose();
    _description.dispose();
    super.dispose();
  }

  /// What is still missing, in the order the form asks for it.
  String? _missing() {
    final price = double.tryParse(_price.text) ?? 0;
    if (price <= 0) return 'צריך למלא מחיר';
    if (int.tryParse(_km.text) == null) return 'צריך למלא קילומטראז\'';
    if (_hand == null) return 'צריך לבחור יד';
    if (_area == null) return 'צריך לבחור אזור';
    return null;
  }

  Future<void> _publish(Vehicle vehicle) async {
    FocusScope.of(context).unfocus();
    final missing = _missing();
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }

    setState(() {
      _error = null;
      _publishing = true;
    });

    final publisher = ref.read(vehiclePublisherProvider);
    try {
      final gov = await publisher.registry(vehicle);
      final km = int.parse(_km.text);

      // The same question the ordinary flow asks: a reading below the last
      // official test is usually a typo and occasionally worse.
      final warning =
          Validators.kmAgainstLastTest(enteredKm: km, lastTestKm: gov.lastTestKm);
      if (warning != null) {
        if (!mounted) return;
        if (!await _confirmKm(warning)) {
          if (mounted) setState(() => _publishing = false);
          return;
        }
      }

      final carId = await publisher.publish(
        vehicle: vehicle,
        gov: gov,
        price: double.parse(_price.text),
        km: km,
        hand: _hand!,
        area: _area!,
        reason: _reason.text,
        description: _description.text,
      );
      if (mounted) context.pushReplacement('/car/$carId');
    } on PublishRefused catch (e) {
      if (!mounted) return;
      setState(() {
        _publishing = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _publishing = false;
        _error = 'לא הצלחנו לפרסם. נסו שוב';
      });
    }
  }

  Future<bool> _confirmKm(String warning) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(Icons.speed, color: dialogContext.colors.warnText),
        title: const Text('לבדוק את הקילומטראז\''),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(warning, style: AppText.body),
            const SizedBox(height: 12),
            Text(
              'ייתכן שזו טעות הקלדה. אם המספר נכון — למשל לאחר החלפת מד אוץ — '
              'אפשר להמשיך, וההפרש יוצג לקונים לצד הנתון הרשמי.',
              style: dialogContext.text.bodySmMuted,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('חזרה לתיקון'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('המספר נכון, פרסם'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final vehicleAsync = ref.watch(vehicleProvider(widget.vehicleId));

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('פרסום למכירה'),
      ),
      body: SafeArea(
        child: vehicleAsync.when(
          loading: () => const FlowLoading(),
          error: (_, __) => ErrorRetry(
            message: 'לא הצלחנו לטעון את הרכב',
            onRetry: () => ref.invalidate(vehicleProvider(widget.vehicleId)),
          ),
          data: (vehicle) => vehicle == null
              ? const FlowMessage(
                  icon: Icons.search_off,
                  title: 'הרכב לא נמצא',
                  body: 'ייתכן שהוא הועבר לבעלים אחרים או שהוסר מהרכבים שלכם.',
                )
              : _form(vehicle),
        ),
      ),
    );
  }

  Widget _form(Vehicle vehicle) {
    final gov = vehicle.govSnapshot ?? const {};

    if (vehicle.isListed) {
      return FlowMessage(
        icon: Icons.storefront_outlined,
        title: 'הרכב כבר מפורסם',
        body: 'כדי לפרסם מחדש, קודם הסירו את המודעה הקיימת.',
        action: vehicle.activeCarId == null
            ? null
            : OutlinedButton(
                onPressed: () => context.push('/car/${vehicle.activeCarId}'),
                child: const Text('פתחו את המודעה'),
              ),
      );
    }

    if (!_kmSeeded) {
      _kmSeeded = true;
      if (vehicle.currentKm > 0) _km.text = '${vehicle.currentKm}';
    }

    final services =
        ref.watch(vehicleServicesProvider(vehicle.id)).valueOrNull ?? const [];

    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        FlowCarHeader(
          title: '${gov['make'] ?? ''} ${gov['model'] ?? ''}',
          details: ['${gov['year'] ?? ''}', '${gov['color'] ?? ''}'],
          footer: Text(
            'פרטי הרכב יילקחו ממרשם הרכב ברגע הפרסום',
            style: AppText.bodySm.copyWith(color: context.colors.onBrand),
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        if (vehicle.serviceCount > 0) ...[
          _HistoryNotice(vehicle: vehicle),
          const SizedBox(height: AppSpace.lg),
        ],
        FormSection(
          icon: Icons.sell_outlined,
          title: 'מחיר וקילומטראז\'',
          children: [
            TextField(
              controller: _price,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(8),
              ],
              decoration: const InputDecoration(
                labelText: 'מחיר מבוקש (₪)',
                hintText: '95000',
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            TextField(
              controller: _km,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(7),
              ],
              decoration: const InputDecoration(
                labelText: 'קילומטראז\' היום',
                helperText: 'מהתיק שלכם — עדכנו אם הרכב נסע מאז',
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            HandField(
              value: _hand,
              onChanged: (v) => setState(() => _hand = v),
            ),
          ],
        ),
        FormSection(
          icon: Icons.notes_rounded,
          title: 'אזור ותיאור',
          children: [
            AreaField(
              value: _area,
              onChanged: (v) => setState(() => _area = v),
            ),
            const SizedBox(height: AppSpace.lg),
            TextField(
              controller: _description,
              maxLines: 4,
              maxLength: 600,
              decoration: const InputDecoration(
                labelText: 'כמה מילים על הרכב (לא חובה)',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: AppSpace.md),
            TextField(
              controller: _reason,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'סיבת המכירה (לא חובה)',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
        if (services.isNotEmpty) ...[
          Row(
            children: [
              const IconTile(icon: Icons.visibility_outlined, size: 30),
              const SizedBox(width: AppSpace.sm),
              Text('מה שהקונה יראה',
                  style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          // The real widget, not a mockup of it — what is previewed here is
          // literally what renders on the listing.
          ServiceTimeline(records: services, showFooter: false),
          const SizedBox(height: AppSpace.lg),
        ],
        if (!AppConfig.storageEnabled) ...[
          Text(
            'העלאת תמונות אינה זמינה כרגע. המודעה תתפרסם בלי תמונות.',
            style: context.text.bodySmMuted,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        if (_error != null) ...[
          ErrorNote(message: _error!),
          const SizedBox(height: AppSpace.lg),
        ],
        PrimaryButton(
          label: 'פרסמו למכירה',
          loading: _publishing,
          onPressed: () => _publish(vehicle),
        ),
        const SizedBox(height: AppSpace.md),
        Text(
          'ההוצאות שלכם והמסמכים שלא סימנתם לשיתוף יישארו פרטיים.',
          style: context.text.caption,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _HistoryNotice extends StatelessWidget {
  const _HistoryNotice({required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final progress = vehicle.documentedProgress;
    final badged = progress.earned;

    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: badged ? c.tealLight : c.warnBg,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        children: [
          IconTile(
            icon: badged ? Icons.workspace_premium_outlined : Icons.history,
            size: 34,
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(
              badged
                  ? 'התיק שלכם יוצג לקונים, והמודעה תסומן ב"תיק מתועד" · '
                      '${progress.depthLabel}.'
                  : 'התיק שלכם יוצג לקונים. התג "תיק מתועד" ניתן מ-'
                      '${Vehicle.documentedMinRecords} רשומות לאורך '
                      '${Vehicle.documentedMinMonths} חודשים.',
              style: AppText.bodySm.copyWith(
                color: badged ? c.tealText : c.warnText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
