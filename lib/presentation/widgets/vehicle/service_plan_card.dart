import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/guide/car_guide.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/car_due.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/vehicle.dart';
import '../../providers/vehicle_provider.dart';
import '../../screens/buyer/add_service_screen.dart';
import '../app_card.dart';
import '../icon_tile.dart';

String _km(int n) => '${MoneyFormatter.thousands(n)} ק"מ';

/// The next periodic service, by the interval in the car's own book.
///
/// The interval is asked for rather than supplied: see `CarDue.nextService`
/// for why the app does not fill one in.
class ServicePlanCard extends ConsumerWidget {
  const ServicePlanCard({super.key, required this.vehicle});

  final Vehicle vehicle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(vehicleServicesProvider(vehicle.id));
    final records = services.valueOrNull ?? const [];
    final last = CarDue.lastRoutine(records);
    final due = CarDue.nextService(vehicle: vehicle, services: records);
    final c = context.colors;

    final List<Widget> body;
    if (!vehicle.hasServicePlan) {
      body = [
        Text(
          'לכל דגם ומנוע יש מרווח טיפולים אחר. העתיקו אותו פעם אחת מספר הרכב, '
          'ונזכיר לכם לפני כל טיפול.',
          style: context.text.bodySmMuted,
        ),
        const SizedBox(height: AppSpace.md),
        FilledButton(
          onPressed: () => _PlanDialog.show(context, vehicle),
          child: const Text('מילוי לפי ספר הרכב'),
        ),
      ];
    } else {
      body = [
        if (due != null) ...[
          Text(
            due.date == null && due.kmLeft == null
                ? 'עדכנו קילומטראז\' כדי לדעת מתי'
                : due.when,
            style: AppText.h3.copyWith(
              fontWeight: FontWeight.w800,
              color: due.isOverdue
                  ? c.errorRed
                  : due.isDueSoon
                      ? c.warnText
                      : null,
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
          Text(
            [
              if (due.date != null) 'עד ${DateFormatter.format(due.date!)}',
              if (vehicle.serviceEveryKm != null && last!.km > 0)
                'עד ${_km(last.km + vehicle.serviceEveryKm!)}',
            ].join(' או '),
            style: context.text.bodySmMuted,
          ),
          if (due.date != null && due.kmLeft != null)
            Text('המוקדם מביניהם', style: context.text.caption),
        ] else if (services.hasValue) ...[
          Text(
            'רשמו את הטיפול התקופתי האחרון, עם התאריך והקילומטראז\', ונחשב '
            'ממנו את הבא.',
            style: context.text.bodySmMuted,
          ),
          const SizedBox(height: AppSpace.md),
          FilledButton(
            onPressed: () => Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => AddServiceScreen(
                    vehicleId: vehicle.id, currentKm: vehicle.currentKm),
              ),
            ),
            child: const Text('הוספת הטיפול האחרון'),
          ),
        ],
        const SizedBox(height: AppSpace.sm),
        Text('לפי ספר הרכב: כל ${_interval(vehicle)}',
            style: context.text.caption),
        if (vehicle.knownKm > 0)
          Text(
            'קילומטראז\' אחרון: ${_km(vehicle.knownKm)}${_readOn(vehicle)}',
            style: context.text.caption,
          ),
      ];
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.build_outlined, size: 40),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text('הטיפול הבא',
                    style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          ...body,
          if (vehicle.hasServicePlan) ...[
            const SizedBox(height: AppSpace.xs),
            Wrap(
              spacing: AppSpace.sm,
              children: [
                TextButton(
                  onPressed: () => _OdometerDialog.show(context, vehicle),
                  child: const Text('עדכון קילומטראז\''),
                ),
                TextButton(
                  onPressed: () => _PlanDialog.show(context, vehicle),
                  child: const Text('שינוי המרווח'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _interval(Vehicle v) {
    final km = v.serviceEveryKm, months = v.serviceEveryMonths;
    return [
      if (km != null) _km(km),
      if (months != null)
        if (months == 12)
          'שנה'
        else if (months == 24)
          'שנתיים'
        else
          months == 1 ? 'חודש' : '$months חודשים',
    ].join(' או ');
  }

  static String _readOn(Vehicle v) {
    final at = v.odometerAt;
    // Only when that reading is the one being shown.
    if (at == null || (v.odometerKm ?? 0) < v.currentKm) return '';
    return ' (עודכן ${DateFormatter.format(at)})';
  }
}

class _PlanDialog extends ConsumerStatefulWidget {
  const _PlanDialog(this.vehicle);
  final Vehicle vehicle;

  static Future<void> show(BuildContext context, Vehicle v) =>
      showDialog<void>(context: context, builder: (_) => _PlanDialog(v));

  @override
  ConsumerState<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends ConsumerState<_PlanDialog> {
  late final _kmField =
      TextEditingController(text: '${widget.vehicle.serviceEveryKm ?? ''}');
  late final _months =
      TextEditingController(text: '${widget.vehicle.serviceEveryMonths ?? ''}');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _kmField.dispose();
    _months.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final km = int.tryParse(_kmField.text);
    final months = int.tryParse(_months.text);
    // Wide enough for any real book, narrow enough to catch "15" for 15,000.
    if (km != null && (km < 1000 || km > 100000)) {
      setState(() => _error = 'הקילומטרים צריכים להיות בין 1,000 ל-100,000.');
      return;
    }
    if (months != null && (months < 1 || months > 60)) {
      setState(() => _error = 'החודשים צריכים להיות בין 1 ל-60.');
      return;
    }
    if (km == null && months == null && !widget.vehicle.hasServicePlan) {
      setState(() => _error = 'מלאו לפחות אחד מהשניים.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(vehicleRepositoryProvider)
          .setServicePlan(widget.vehicle.id, everyKm: km, everyMonths: months);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'לא נשמר. נסו שוב.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final make = '${widget.vehicle.govSnapshot?['make'] ?? ''}'.trim();
    final manual = manualFor(make);
    return AlertDialog(
      scrollable: true,
      title: const Text('מרווח הטיפולים'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'המספרים נמצאים בספר הרכב או בחוברת השירות, בפרק על טיפולים '
            'תקופתיים. אין לכם ספר? מוסך מורשה של היצרן יכול לומר לכם.',
            style: context.text.bodySmMuted,
          ),
          if (manual != null)
            TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text('ספרי הרכב באתר של $make'),
              onPressed: () =>
                  launchUrl(manual, mode: LaunchMode.externalApplication),
            ),
          const SizedBox(height: AppSpace.lg),
          TextField(
            controller: _kmField,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: const InputDecoration(labelText: 'כל כמה ק"מ'),
          ),
          const SizedBox(height: AppSpace.md),
          TextField(
            controller: _months,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            decoration: const InputDecoration(labelText: 'כל כמה חודשים'),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            'נוסעים הרבה בעיר, באבק או בנסיעות קצרות? בדקו אם בספר יש מרווח '
            'קצר יותר לתנאים כאלה.',
            style: context.text.caption,
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(_error!,
                style: AppText.bodySm.copyWith(color: context.colors.errorRed)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('ביטול'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('שמירה'),
        ),
      ],
    );
  }
}

/// Asks for the reading on the dashboard.
Future<void> showOdometerDialog(BuildContext context, Vehicle v) =>
    _OdometerDialog.show(context, v);

class _OdometerDialog extends ConsumerStatefulWidget {
  const _OdometerDialog(this.vehicle);
  final Vehicle vehicle;

  static Future<void> show(BuildContext context, Vehicle v) =>
      showDialog<void>(context: context, builder: (_) => _OdometerDialog(v));

  @override
  ConsumerState<_OdometerDialog> createState() => _OdometerDialogState();
}

class _OdometerDialogState extends ConsumerState<_OdometerDialog> {
  final _field = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final km = int.tryParse(_field.text) ?? 0;
    final floor = widget.vehicle.currentKm;
    if (km < floor) {
      setState(() => _error = 'בתיק כבר רשום ${_km(floor)}.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(vehicleRepositoryProvider)
          .updateOdometer(widget.vehicle.id, km);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'לא נשמר. נסו שוב.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('כמה כתוב במד הקילומטרים?'),
      content: TextField(
        controller: _field,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(7),
        ],
        onChanged: (_) => setState(() => _error = null),
        decoration: InputDecoration(
          hintText: '${widget.vehicle.knownKm}',
          errorText: _error,
          helperText: 'משמש לחישוב התזכורות, ולא מוצג לקונים.',
          helperMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('ביטול'),
        ),
        FilledButton(
          onPressed: _busy || _field.text.isEmpty ? null : _save,
          child: const Text('שמירה'),
        ),
      ],
    );
  }
}
