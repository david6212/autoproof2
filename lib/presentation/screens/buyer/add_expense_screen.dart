import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/expense.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/form_section.dart';

/// Reads an amount the way people write one: `243.50`, `243,5`, `1,200`.
/// Rounded to the shekel, which is how the app keeps money.
int? parseShekels(String text) {
  var t = text.trim();
  // A comma before exactly three digits separates thousands.
  t = t.replaceAll(RegExp(r',(?=\d{3}(\D|$))'), '').replaceAll(',', '.');
  return double.tryParse(t)?.round();
}

/// Logs a running cost, or fixes one already logged.
///
/// Editing is allowed here and refused for service records, which looks
/// inconsistent until you remember who each ledger is for: a service record is
/// evidence shown to a stranger, an expense is the owner's own note to self. A
/// mistyped refuel should cost one tap to fix, not a correction record.
class AddExpenseScreen extends ConsumerStatefulWidget {
  const AddExpenseScreen({super.key, required this.vehicleId, this.existing});

  final String vehicleId;

  /// Set when editing rather than adding.
  final Expense? existing;

  @override
  ConsumerState<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends ConsumerState<AddExpenseScreen> {
  late ExpenseType _type = widget.existing?.type ?? ExpenseType.fuel;
  late final _amount = TextEditingController(
    text: widget.existing?.amount.toString() ?? '',
  );
  late final _litres = TextEditingController(
    text: widget.existing?.litres?.toStringAsFixed(2) ?? '',
  );
  late final _km = TextEditingController(
    text: widget.existing?.km?.toString() ?? '',
  );
  late final _title = TextEditingController(text: widget.existing?.title ?? '');
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late DateTime _date = widget.existing?.date ?? DateTime.now();

  String? _error;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;
  bool get _isFuel => _type == ExpenseType.fuel;

  /// Says what will be stored when it is not what was typed.
  String? get _rounded {
    final n = parseShekels(_amount.text);
    final exact = RegExp(r'^\d+$').hasMatch(_amount.text.replaceAll(',', ''));
    return n == null || exact ? null : 'יישמר ${MoneyFormatter.format(n)}';
  }

  @override
  void dispose() {
    _amount.dispose();
    _litres.dispose();
    _km.dispose();
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1990),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  /// A refuel that says how far the car has gone also answers the question
  /// the service reminders depend on. Only a fresh, plausible reading: a slip
  /// of a digit here would move every reminder.
  void _noteOdometer(int? km) {
    final v = ref.read(vehicleProvider(widget.vehicleId)).valueOrNull;
    if (km == null || v == null || km <= v.knownKm) return;
    if (v.knownKm > 0 && km - v.knownKm > 20000) return;
    if (DateTime.now().difference(_date).inDays > 30) return;
    ref
        .read(vehicleRepositoryProvider)
        .updateOdometer(v.id, km)
        // The expense is saved; this was a favour on the side.
        .catchError((Object _) {});
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('למחוק את ההוצאה?'),
        content: Text(
          '${widget.existing!.displayTitle} · '
          '${MoneyFormatter.format(widget.existing!.amount)}',
          style: AppText.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('ביטול'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('מחקו'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(expenseActionsProvider)
          .remove(widget.vehicleId, widget.existing!.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'לא הצלחנו למחוק. נסו שוב';
      });
    }
  }

  Future<void> _save() async {
    final amount = parseShekels(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'צריך למלא סכום');
      return;
    }
    final litresText = _litres.text.trim().replaceAll(',', '.');
    final litres = double.tryParse(litresText);
    if (_isFuel &&
        litresText.isNotEmpty &&
        (litres == null || litres <= 0 || litres > 300)) {
      setState(() => _error = 'בדקו את מספר הליטרים');
      return;
    }
    final km = _isFuel ? int.tryParse(_km.text) : null;

    setState(() {
      _error = null;
      _saving = true;
    });

    final expense = Expense(
      id: widget.existing?.id ?? '',
      type: _type,
      title: _title.text,
      date: _date,
      amount: amount,
      litres: _isFuel ? litres : null,
      km: km,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      createdAt: widget.existing?.createdAt ?? DateTime.now(),
    );

    try {
      final actions = ref.read(expenseActionsProvider);
      if (_isEdit) {
        await actions.update(widget.vehicleId, expense);
      } else {
        await actions.add(widget.vehicleId, expense);
        _noteOdometer(km);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'לא הצלחנו לשמור. נסו שוב';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'עריכת הוצאה' : 'הוספת הוצאה'),
        actions: [
          if (_isEdit)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'מחקו',
              onPressed: _saving ? null : _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: [
            FormSection(
              icon: Icons.payments_outlined,
              title: 'ההוצאה',
              children: [
                TextField(
                  controller: _amount,
                  autofocus: !_isEdit,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  // The point is let through. Filtering it out turned 243.50
                  // into 24,350.
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                    LengthLimitingTextInputFormatter(10),
                  ],
                  style: AppText.h1.copyWith(fontWeight: FontWeight.w800),
                  onChanged: (_) => setState(() => _error = null),
                  decoration: InputDecoration(
                    labelText: 'סכום (₪)',
                    helperText: _rounded,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    for (final t in ExpenseType.values)
                      ChoiceChip(
                        label: Text(t.label),
                        selected: _type == t,
                        onSelected: (_) => setState(() => _type = t),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.lg),
                DateField(date: _date, onTap: _pickDate),
                if (_isFuel) ...[
                  const SizedBox(height: AppSpace.lg),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _litres,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'ליטרים',
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: TextField(
                          controller: _km,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(
                            labelText: 'ק"מ במד',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    'לא חובה. אם תמלאו את שניהם בכל תדלוק, נחשב צריכת דלק '
                    'משוערת. הק"מ יעדכן גם את התזכורות לטיפול.',
                    style: context.text.caption,
                  ),
                ],
              ],
            ),
            FormSection(
              icon: Icons.notes_rounded,
              title: 'פרטים נוספים',
              children: [
                TextField(
                  controller: _title,
                  decoration: InputDecoration(
                    labelText: 'תיאור (לא חובה)',
                    hintText: _isFuel ? 'תחנת דלק' : _type.label,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'הערות (לא חובה)',
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(AppSpace.md),
                decoration: BoxDecoration(
                  color: colors.errorBg,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Text(
                  _error!,
                  style: AppText.bodySm.copyWith(color: colors.errorRed),
                ),
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            const SizedBox(height: AppSpace.sm),
            PrimaryButton(
              label: _isEdit ? 'שמרו שינויים' : 'שמרו',
              loading: _saving,
              onPressed: _save,
            ),
            const SizedBox(height: AppSpace.md),
            Text(
              'ההוצאות שלכם פרטיות. הן לא מוצגות לקונים, גם לא כשהרכב מפורסם '
              'למכירה.',
              style: context.text.caption,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
