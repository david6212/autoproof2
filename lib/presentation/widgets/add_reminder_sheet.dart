import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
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
  });

  /// Which kind to open on, when the sheet was opened from somewhere that
  /// already knows — the insurance prompt does.
  final ReminderType? initialType;

  /// A date to start from. Only ever a **suggestion the owner can change**:
  /// the app has no way to know when a private insurance contract ends, and a
  /// pre-filled date that is silently wrong is worse than an empty one.
  final DateTime? initialDate;

  final String vehicleId;

  static Future<void> show(
    BuildContext context,
    String vehicleId, {
    ReminderType? initialType,
    DateTime? initialDate,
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
            ),
          ),
    );
  }

  @override
  ConsumerState<AddReminderSheet> createState() => _AddReminderSheetState();
}

class _AddReminderSheetState extends ConsumerState<AddReminderSheet> {
  late ReminderType _type = widget.initialType ?? ReminderType.timingBelt;
  final _title = TextEditingController();
  final _km = TextEditingController();
  late DateTime? _date = widget.initialDate;
  bool _saving = false;
  String? _error;

  /// Mileage reminders make no sense as a date, and vice versa. The sheet
  /// switches rather than showing both and letting the owner fill in nothing.
  bool get _byKm => _type == ReminderType.serviceKm;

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
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 365 * 10)),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final missing =
        _byKm
            ? (int.tryParse(_km.text) == null
                ? 'כתבו באיזה קילומטראז\' להזכיר'
                : null)
            : (_date == null ? 'בחרו תאריך' : null);
    setState(() => _error = missing);
    if (missing != null) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(vehicleRepositoryProvider)
          .addReminder(
            widget.vehicleId,
            VehicleReminder(
              id: '',
              type: _type,
              title:
                  _title.text.trim().isEmpty ? _type.label : _title.text.trim(),
              dueDate: _byKm ? null : _date,
              dueKm: _byKm ? int.tryParse(_km.text.replaceAll(',', '')) : null,
              createdAt: DateTime.now(),
            ),
          );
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

  @override
  Widget build(BuildContext context) {
    // The first test reminder is created from official data, so it is not
    // offered here — two for the same date would just be noise. It is when
    // the sheet was opened for the next one, after that was marked done.
    final offered = [
      for (final t in ReminderType.values)
        if (t != ReminderType.test || widget.initialType == t) t,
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
              const Text('תזכורת חדשה', style: AppText.h3),
              const SizedBox(height: AppSpace.lg),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  for (final t in offered)
                    ChoiceChip(
                      label: Text(t.label),
                      selected: _type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.lg),
              TextField(
                controller: _title,
                decoration: InputDecoration(
                  labelText: 'שם התזכורת',
                  hintText: _type.label,
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              if (_byKm)
                TextField(
                  controller: _km,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'להזכיר בקילומטראז\'',
                    hintText: '100000',
                  ),
                )
              else
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: InputDecorator(
                    decoration: const InputDecoration(labelText: 'תאריך'),
                    child: Text(
                      _date == null
                          ? 'בחרו תאריך'
                          : '${_date!.day}/${_date!.month}/${_date!.year}',
                      style:
                          _date == null ? context.text.bodyMuted : AppText.body,
                    ),
                  ),
                ),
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
                  label: 'שמרו תזכורת',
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
