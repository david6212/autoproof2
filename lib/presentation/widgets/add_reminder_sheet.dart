import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/car_due.dart';
import '../../core/utils/date_formatter.dart';
import '../../core/utils/money_formatter.dart';
import '../../data/models/vehicle_reminder.dart';
import '../providers/phone_alerts_provider.dart';
import '../providers/vehicle_provider.dart';
import 'primary_button_widget.dart';

/// Adds a reminder the owner sets themselves.
///
/// Only the test date is ever created automatically, because it is the one
/// date the vehicle registry actually publishes. Everything else — the timing
/// belt, the insurance renewal, a service due at a mileage — is the owner's to
/// enter. Shipping a table of "recommended" intervals would mean the app
/// asserting something about their particular car that we have no source for.
class AddReminderSheet extends ConsumerStatefulWidget {
  const AddReminderSheet({
    super.key,
    required this.vehicleId,
    this.initialType,
    this.initialDate,
    this.editing,
    this.knownKm = 0,
  });

  /// Which kind to open on, when the sheet was opened from somewhere that
  /// already knows — the insurance prompt does.
  final ReminderType? initialType;

  /// A date to start from. Only ever a **suggestion the owner can change**:
  /// the app has no way to know when a private insurance contract ends, and a
  /// pre-filled date that is silently wrong is worse than an empty one.
  final DateTime? initialDate;

  final String vehicleId;

  /// The reminder being changed, or null for a new one.
  final VehicleReminder? editing;

  /// The car's furthest known reading. Zero when unknown.
  final int knownKm;

  static Future<void> show(
    BuildContext context,
    String vehicleId, {
    ReminderType? initialType,
    DateTime? initialDate,
    VehicleReminder? editing,
    int knownKm = 0,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (_) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: AddReminderSheet(
              vehicleId: vehicleId,
              initialType: initialType,
              initialDate: initialDate,
              editing: editing,
              knownKm: knownKm,
            ),
          ),
    );
  }

  @override
  ConsumerState<AddReminderSheet> createState() => _AddReminderSheetState();
}

class _AddReminderSheetState extends ConsumerState<AddReminderSheet> {
  late ReminderType _type =
      widget.editing?.type ?? widget.initialType ?? ReminderType.custom;
  late final _title = TextEditingController(text: widget.editing?.title);
  late final _km = TextEditingController(
    text: widget.editing?.dueKm == null ? '' : '${widget.editing!.dueKm}',
  );
  late DateTime? _date = widget.editing?.dueDate ?? widget.initialDate;
  bool _saving = false;
  String? _error;

  /// A test and a policy end on a day. A belt and a service come at a
  /// mileage or after a time, whichever is first, so those take either.
  bool get _takesKm =>
      _type == ReminderType.serviceKm || _type == ReminderType.timingBelt;

  bool get _isEdit => widget.editing != null;

  int? get _kmValue => int.tryParse(_km.text.replaceAll(',', ''));

  void _quick(int months) {
    final now = DateTime.now();
    setState(() {
      _date = CarDue.addMonths(DateTime(now.year, now.month, now.day), months);
      _error = null;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _km.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now.add(const Duration(days: 30)),
      // An old reminder being edited may be further back than a year, and the
      // picker refuses to open on a date outside its range.
      firstDate:
          _date != null &&
                  _date!.isBefore(now.subtract(const Duration(days: 365)))
              ? _date!
              : now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365 * 10)),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final km = _takesKm ? _kmValue : null;
    final missing =
        _takesKm
            ? (km == null && _date == null
                ? 'בחרו תאריך או כתבו קילומטראז\''
                : km != null && widget.knownKm > 0 && km <= widget.knownKm
                ? 'ברכב כבר רשומים ${MoneyFormatter.thousands(widget.knownKm)} '
                    'ק"מ. כתבו קילומטראז\' גבוה יותר'
                : null)
            : _date == null
            ? 'בחרו תאריך'
            : _type == ReminderType.custom && _title.text.trim().isEmpty
            ? 'כתבו על מה להזכיר'
            : null;
    setState(() => _error = missing);
    if (missing != null) return;
    final title = _title.text.trim().isEmpty ? _type.label : _title.text.trim();

    setState(() => _saving = true);
    try {
      final repo = ref.read(vehicleRepositoryProvider);
      final reminder = VehicleReminder(
        id: widget.editing?.id ?? '',
        type: _type,
        title: title,
        dueDate: _date,
        dueKm: km,
        createdAt: widget.editing?.createdAt ?? DateTime.now(),
      );
      _isEdit
          ? await repo.updateReminder(widget.vehicleId, reminder)
          : await repo.addReminder(widget.vehicleId, reminder);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'לא נשמר. נסו שוב.';
        });
      }
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  String? get _kmHelper {
    final km = _kmValue;
    if (widget.knownKm <= 0) return null;
    if (km == null || km <= widget.knownKm) {
      return 'ברכב רשומים עכשיו ${MoneyFormatter.thousands(widget.knownKm)} ק"מ';
    }
    return 'עוד ${MoneyFormatter.thousands(km - widget.knownKm)} ק"מ מהיום';
  }

  @override
  Widget build(BuildContext context) {
    // The first test reminder is created from official data, so it is not
    // offered here — two for the same date would just be noise. It is when
    // the sheet was opened for the next one, after that was marked done.
    final offered = [
      for (final t in ReminderType.values)
        if (t != ReminderType.test ||
            widget.initialType == t ||
            widget.editing?.type == t)
          t,
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.lg),
        // A large font and an open keyboard leave little room.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_isEdit ? 'עריכת תזכורת' : 'תזכורת חדשה', style: AppText.h3),
              const SizedBox(height: AppSpace.lg),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  for (final t in offered)
                    ChoiceChip(
                      label: Text(t.label),
                      selected: _type == t,
                      onSelected:
                          (_) => setState(() {
                            _type = t;
                            _error = null;
                          }),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.lg),
              TextField(
                controller: _title,
                decoration: InputDecoration(
                  labelText:
                      _type == ReminderType.custom
                          ? 'על מה להזכיר'
                          : 'שם התזכורת (לא חובה)',
                  hintText:
                      _type == ReminderType.custom
                          ? 'החלפת צמיגים'
                          : _type.label,
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              if (_takesKm) ...[
                TextField(
                  controller: _km,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() => _error = null),
                  decoration: InputDecoration(
                    labelText: 'להזכיר בקילומטראז\'',
                    hintText: '100000',
                    helperText: _kmHelper,
                  ),
                ),
                const SizedBox(height: AppSpace.md),
              ],
              InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: _takesKm ? 'או בתאריך' : 'תאריך',
                  ),
                  child: Text(
                    _date == null
                        ? (_takesKm ? 'בחרו תאריך (לא חובה)' : 'בחרו תאריך')
                        : DateFormatter.format(_date!),
                    style:
                        _date == null ? context.text.bodyMuted : AppText.body,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.sm),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.xs,
                children: [
                  for (final (months, label) in const [
                    (1, 'בעוד חודש'),
                    (3, 'בעוד 3 חודשים'),
                    (6, 'בעוד חצי שנה'),
                    (12, 'בעוד שנה'),
                  ])
                    ActionChip(
                      label: Text(label),
                      onPressed: () => _quick(months),
                    ),
                ],
              ),
              if (_takesKm) ...[
                const SizedBox(height: AppSpace.xs),
                Text('נזכיר לפי מה שיגיע קודם.', style: context.text.caption),
              ],
              if (_error != null) ...[
                const SizedBox(height: AppSpace.sm),
                Text(
                  _error!,
                  style: AppText.bodySm.copyWith(
                    color: context.colors.errorRed,
                  ),
                ),
              ],
              const SizedBox(height: AppSpace.xl),
              SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  label: _isEdit ? 'שמרו שינויים' : 'שמרו תזכורת',
                  loading: _saving,
                  onPressed: _save,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Text(
                ref.watch(phoneNotifierProvider).supported &&
                        !ref.watch(phoneAlertsProvider)
                    ? 'רוצים לקבל את זה גם כשהאפליקציה סגורה? הדליקו "התראות '
                        'בטלפון" במסך ההתראות.'
                    : 'התזכורת תופיע גם במסך ההתראות.',
                style: context.text.caption,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
