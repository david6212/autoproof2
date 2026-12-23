import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/thousands_input_formatter.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/car_model.dart';
import '../../providers/cars_provider.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/form_section.dart';
import '../../widgets/listing_fields.dart';
import '../../widgets/primary_button_widget.dart';

/// Changes what the SELLER said about the car. What the registry said is not
/// here: it is replaced by asking the registry again, never by typing.
class EditListingScreen extends ConsumerWidget {
  const EditListingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(myActiveListingProvider)
        .when(
          // A later snapshot must not swap the form out from under the seller.
          skipLoadingOnReload: true,
          loading:
              () => const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              ),
          error:
              (_, __) => Scaffold(
                appBar: AppBar(title: const Text('עריכת המודעה')),
                body: ErrorRetry(
                  message: 'לא הצלחנו לטעון את המודעה',
                  onRetry: () => ref.invalidate(activeCarsProvider),
                ),
              ),
          data:
              (car) =>
                  car == null
                      ? Scaffold(
                        appBar: AppBar(title: const Text('עריכת המודעה')),
                        body: const Center(child: Text('אין לכם מודעה פעילה')),
                      )
                      : _Form(key: ValueKey(car.id), car: car),
        );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({super.key, required this.car});
  final CarModel car;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  /// The listing as it was when the form opened: what "changed" means.
  late final CarModel _was = widget.car;

  late final _price = TextEditingController(
    text: ThousandsInputFormatter.format('${_was.price.round()}'),
  );
  late final _km = TextEditingController(
    text: ThousandsInputFormatter.format('${_was.km}'),
  );
  late final _description = TextEditingController(text: _was.description);
  late final _reason = TextEditingController(text: _was.reasonForSelling);

  // A listing from before the shared list may hold an area it does not know,
  // and one from before the question has no stated hand.
  late String? _area = listingAreas.contains(_was.area) ? _was.area : null;
  late int? _hand =
      _was.handStated && _was.hand >= 1 && _was.hand <= HandField.max
          ? _was.hand
          : null;

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    _km.dispose();
    _description.dispose();
    _reason.dispose();
    super.dispose();
  }

  static int? _number(TextEditingController c) =>
      int.tryParse(c.text.replaceAll(',', ''));

  /// Only what differs, so saving a new price does not rewrite the rest.
  Map<String, Object> get _changes {
    final price = _number(_price);
    final km = _number(_km);
    final description = _description.text.trim();
    final reason = _reason.text.trim();
    return {
      if (price != null && price != _was.price.round())
        'price': price.toDouble(),
      if (km != null && km != _was.km) 'km': km,
      if (_area != null && _area != _was.area) 'area': _area!,
      if (_hand != null && (!_was.handStated || _hand != _was.hand)) ...{
        'hand': _hand!,
        'handStated': true,
      },
      if (description != _was.description.trim()) 'description': description,
      if (reason != _was.reasonForSelling.trim()) 'reasonForSelling': reason,
    };
  }

  bool get _valid => (_number(_price) ?? 0) > 0 && _number(_km) != null;

  /// Emptying a field is a change too, though not one that can be saved.
  bool get _dirty => !_valid || _changes.isNotEmpty;

  String? get _kmWarning {
    final km = _number(_km);
    if (km == null) return null;
    return Validators.kmAgainstLastTest(
      enteredKm: km,
      lastTestKm: (_was.govSnapshot?['lastTestKm'] as num?)?.toInt(),
    );
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final changes = _changes;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(carRepositoryProvider).updateDetails(_was.id, changes);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'לא הצלחנו לשמור. בדקו את החיבור ונסו שוב.';
        });
      }
      return;
    }
    if (!mounted) return;
    ref.invalidate(carByIdProvider(_was.id));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('המודעה עודכנה')));
    popOrHome(context);
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_dirty) {
      final ok = await showDialog<bool>(
        context: context,
        builder:
            (d) => AlertDialog(
              title: const Text('לצאת בלי לשמור?'),
              content: const Text('השינויים שעשיתם לא יישמרו במודעה.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(d, false),
                  child: const Text('להמשיך לערוך'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(d, true),
                  child: const Text('לצאת'),
                ),
              ],
            ),
      );
      if (ok != true || !mounted) return;
    }
    popOrHome(context);
  }

  @override
  Widget build(BuildContext context) {
    final price = _number(_price) ?? 0;
    final before = _was.price.round();
    final warning = _kmWarning;

    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('עריכת המודעה'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'חזרה למודעה שלי',
            onPressed: _leave,
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpace.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _was.title,
                        style: AppText.h2.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        'פרטי הרכב ממרשם הרכב לא נערכים כאן.',
                        style: context.text.bodySmMuted,
                      ),
                      const SizedBox(height: AppSpace.lg),
                      FormSection(
                        icon: Icons.sell_outlined,
                        title: 'מחיר וקילומטראז\'',
                        children: [
                          TextField(
                            controller: _price,
                            keyboardType: TextInputType.number,
                            inputFormatters: const [ThousandsInputFormatter()],
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'מחיר',
                              suffixText: '₪',
                            ),
                          ),
                          if (price > 0 && price != before) ...[
                            const SizedBox(height: AppSpace.xs),
                            Text(
                              'המחיר במודעה עכשיו: '
                              '${MoneyFormatter.format(_was.price)}'
                              '${price < before ? '. מי ששמר את הרכב יראה '
                                      'שהמחיר ירד.' : ''}',
                              style: context.text.bodySmMuted,
                            ),
                          ],
                          const SizedBox(height: AppSpace.md),
                          TextField(
                            controller: _km,
                            keyboardType: TextInputType.number,
                            inputFormatters: const [ThousandsInputFormatter()],
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'קילומטראז\'',
                              suffixText: 'ק"מ',
                            ),
                          ),
                          if (warning != null) ...[
                            const SizedBox(height: AppSpace.xs),
                            Text(
                              '$warning ההפרש יוצג לקונים.',
                              style: AppText.bodySm.copyWith(
                                color: context.colors.warnText,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpace.md),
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
                          const SizedBox(height: AppSpace.md),
                          TextField(
                            controller: _description,
                            maxLines: 4,
                            maxLength: 600,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'כמה מילים על הרכב',
                              alignLabelWithHint: true,
                            ),
                          ),
                          const SizedBox(height: AppSpace.md),
                          TextField(
                            controller: _reason,
                            maxLines: 3,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'סיבת המכירה',
                              alignLabelWithHint: true,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(AppSpace.lg),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  border: Border(
                    top: BorderSide(color: context.colors.cardBorder),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null || !_valid) ...[
                      Text(
                        _error ?? 'כדי לשמור, מלאו מחיר וקילומטראז\'',
                        style:
                            _error == null
                                ? context.text.bodySmMuted
                                : AppText.bodySm.copyWith(
                                  color: context.colors.errorRed,
                                ),
                      ),
                      const SizedBox(height: AppSpace.sm),
                    ],
                    PrimaryButton(
                      label: 'שמרו שינויים',
                      loading: _saving,
                      onPressed: _valid && _changes.isNotEmpty ? _save : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
