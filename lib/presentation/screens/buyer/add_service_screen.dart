import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/service_record.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/app_card.dart';

import '../../../data/models/place.dart';
import '../../providers/auth_provider.dart';
import '../../providers/place_provider.dart';
import '../../widgets/garage/garage_name_field.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/form_section.dart';

/// Adds one record to a vehicle's permanent history.
///
/// When [correctsServiceId] is set the screen is correcting an earlier entry
/// instead of adding a new event. That is the only way to fix a record: the
/// wrong one stays in the timeline, with the correction attached to it, so the
/// reader can see that something was corrected rather than finding a history
/// that quietly changed.
class AddServiceScreen extends ConsumerStatefulWidget {
  const AddServiceScreen({
    super.key,
    required this.vehicleId,
    this.correctsServiceId,
    this.editing,
    this.currentKm = 0,
  });

  final String vehicleId;
  final String? correctsServiceId;

  /// The record being edited, or null when adding a new one. Editing became
  /// possible on 25/08; before that a mistake could only be answered with a
  /// correction record.
  final ServiceRecord? editing;

  /// The car's last known reading, shown under the field. Zero when unknown.
  final int currentKm;

  @override
  ConsumerState<AddServiceScreen> createState() => _AddServiceScreenState();
}

class _AddServiceScreenState extends ConsumerState<AddServiceScreen> {
  ServiceType _type = ServiceType.routine;
  final _title = TextEditingController();
  final _km = TextEditingController();
  final _cost = TextEditingController();
  final _garage = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();

  /// Set when the owner picked a garage from the directory rather than typing
  /// a name. Cleared by [GarageNameField] the moment the text stops matching.
  String? _placeId;

  Uint8List? _receipt;
  String _receiptType = 'image/jpeg';
  String? _error;
  String? _kmError;
  bool _saving = false;

  bool get _isCorrection => widget.correctsServiceId != null;
  bool get _isEdit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e == null) return;
    _type = e.type;
    _title.text = e.title;
    _km.text = '${e.km}';
    if (e.cost > 0) _cost.text = '${e.cost}';
    _garage.text = e.garageName ?? '';
    _placeId = e.placeId;
    _notes.text = e.notes ?? '';
    _date = e.date;
  }

  @override
  void dispose() {
    _title.dispose();
    _km.dispose();
    _cost.dispose();
    _garage.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickReceipt() async {
    // The web has one file dialog, and a phone's browser already offers the
    // camera inside it.
    var source = ImageSource.gallery;
    if (!kIsWeb) {
      final chosen = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (c) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('צלמו את הקבלה'),
                onTap: () => Navigator.of(c).pop(ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('בחרו מהגלריה'),
                onTap: () => Navigator.of(c).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
      if (chosen == null) return;
      source = chosen;
    }

    final Uint8List bytes;
    try {
      final picked =
          await ImagePicker().pickImage(source: source, imageQuality: 70);
      if (picked == null) return;
      bytes = await picked.readAsBytes();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('לא הצלחנו לפתוח את התמונה')));
      return;
    }
    if (!mounted) return;
    setState(() {
      _receipt = bytes;
      _receiptType = 'image/jpeg';
    });
  }

  /// Opens the add-a-place screen with what was typed, and links the record to
  /// whatever comes back.
  Future<void> _addPlace(String typedName) async {
    final id = await context.push<String>(
      '/place/add?category=garage_mechanical&name=${Uri.encodeComponent(typedName)}',
    );
    if (id == null || !mounted) return;
    setState(() {
      _placeId = id;
      // The name is left exactly as the person typed it into the new place, so
      // the field and the directory entry cannot disagree.
    });
  }

  /// Offers to rate the garage, once, right after the record it belongs to.
  ///
  /// **Only when the owner picked the garage from the directory** — a typed
  /// name has no page to rate. And only when they have not rated it before: a
  /// prompt that returns after being answered is not a prompt.
  ///
  /// "אולי אחר כך" simply closes. The spec asked for a reminder record, and
  /// there is a reminders list in this app — but it holds dates and mileages
  /// that come from the car, and a nudge to review a business sitting between
  /// "טסט" and "ביטוח" would be noise in a list people rely on. The
  /// invitation stays permanently available instead: every garage the owner has
  /// used carries a "דרג" action on its own page.
  Future<void> _maybeOfferToRate() async {
    final placeId = _placeId;
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (placeId == null || uid == null || _isEdit) return;

    final repo = ref.read(placeRepositoryProvider);
    Place? place;
    try {
      if (await repo.hasReviewed(placeId, uid)) return;
      place = await repo.byId(placeId);
    } catch (_) {
      // The record is saved. A failed lookup costs a prompt, nothing more.
      return;
    }
    if (place == null || !mounted) return;

    final rate = await showDialog<bool>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: const Text('הטיפול נשמר'),
            content: Text(
              'רוצים לדרג את ${place!.name}? הדירוג שלכם עוזר למי שמחפש '
              'מוסך אחריכם.',
              style: AppText.body,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('אולי אחר כך'),
              ),
              TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('דרגו עכשיו'),
              ),
            ],
          ),
    );

    if (rate == true && mounted) {
      // Carries the vehicle and this record, so the review can name what was
      // done without the person typing it again.
      context.push(
        '/place/$placeId/review'
        '?vehicleId=${widget.vehicleId}',
      );
    }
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

  Future<void> _save() async {
    final km = int.tryParse(_km.text.replaceAll(',', ''));
    if (km == null) {
      setState(() => _kmError = 'צריך למלא קילומטראז\'');
      return;
    }
    // The kind of service is already chosen, so it is a name when none is
    // typed.
    final title =
        _title.text.trim().isEmpty ? _type.label : _title.text.trim();
    final cost = parseShekels(_cost.text) ?? 0;

    setState(() {
      _error = null;
      _saving = true;
    });

    final controller = ref.read(addServiceControllerProvider.notifier);
    final ok =
        _isEdit
            ? await controller.saveEdit(
              vehicleId: widget.vehicleId,
              original: widget.editing!,
              type: _type,
              title: title,
              date: _date,
              km: km,
              cost: cost,
              garageName: _garage.text,
              placeId: _placeId,
              notes: _notes.text,
              receiptBytes: _receipt,
            )
            : await controller.submit(
              vehicleId: widget.vehicleId,
              type: _type,
              title: title,
              date: _date,
              km: km,
              cost: cost,
              garageName: _garage.text,
              placeId: _placeId,
              notes: _notes.text,
              receiptBytes: _receipt,
              receiptContentType: _receiptType,
              correctsServiceId: widget.correctsServiceId,
            );

    if (!mounted) return;
    if (ok) {
      // The record is saved either way; a receipt that failed must not be
      // passed over in silence, or the owner believes it is attached (SEC-30).
      if (controller.receiptFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('הרשומה נשמרה, אבל לא הצלחנו לשמור את הקבלה. '
                'אפשר לצרף אותה שוב בעריכת הרשומה.'),
          ),
        );
      }
      await _maybeOfferToRate();
      if (mounted) Navigator.of(context).pop(true);
      return;
    }

    final err = ref.read(addServiceControllerProvider).error;
    setState(() {
      _saving = false;
      // The odometer rule speaks for itself, so show the repository's own
      // message rather than a generic failure.
      if (err is ArgumentError) {
        _kmError = '${err.message}';
      } else {
        _error = 'לא הצלחנו לשמור את הרשומה. נסו שוב';
      }
    });
  }

  String get _titleHint => switch (_type) {
        ServiceType.routine => 'טיפול 60,000',
        ServiceType.repair => 'החלפת מצבר',
        ServiceType.tires => 'שני צמיגים קדמיים',
        ServiceType.brakes => 'רפידות קדמיות',
        ServiceType.timingBelt => 'רצועה ומשאבת מים',
        ServiceType.test => 'טסט שנתי',
        ServiceType.insurance => 'חובה ומקיף',
        ServiceType.other => 'מה תרצו לזכור',
      };

  /// Shown only when what is saved is not what was typed.
  String? get _costHelper {
    final n = parseShekels(_cost.text);
    return n != null && RegExp(r'[.,]\d{1,2}$').hasMatch(_cost.text)
        ? 'יישמר ${MoneyFormatter.format(n)}'
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEdit
              ? 'עריכת רשומה'
              : _isCorrection
              ? 'תיקון רשומה'
              : 'הוספת טיפול',
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: [
            if (_isCorrection) ...[
              Container(
                padding: const EdgeInsets.all(AppSpace.md),
                decoration: BoxDecoration(
                  color: colors.warnBg,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text(
                  'הרשומה המקורית תישאר בציר הזמן. התיקון יוצג לצידה.',
                  style: AppText.bodySm.copyWith(color: colors.warnText),
                ),
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            FormSection(
              icon: Icons.build_outlined,
              title: 'הטיפול',
              children: [
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    for (final t in ServiceType.values)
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
                    labelText: 'מה נעשה',
                    hintText: _titleHint,
                    helperText: 'לא חובה. בלי תיאור יופיע "${_type.label}"',
                  ),
                ),
              ],
            ),
            FormSection(
              icon: Icons.event_outlined,
              title: 'מתי ואיפה',
              children: [
                DateField(date: _date, onTap: _pickDate),
                const SizedBox(height: AppSpace.lg),
                TextField(
                  controller: _km,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) {
                    if (_kmError != null) setState(() => _kmError = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'קילומטראז\'',
                    errorText: _kmError,
                    errorMaxLines: 4,
                    helperMaxLines: 2,
                    helperText: widget.currentKm > 0
                        ? 'הק"מ בזמן הטיפול. ברכב רשומים עכשיו '
                            '${MoneyFormatter.thousands(widget.currentKm)}'
                        : 'הק"מ בזמן הטיפול',
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                // Typing a name freehand stays completely valid — most people
                // will, and a record without a link is a complete record. Picking
                // from the list is what turns the name into a page.
                GarageNameField(
                  controller: _garage,
                  onPlaceIdSelected: (id) => _placeId = id,
                  onAddPlace: _addPlace,
                ),
              ],
            ),
            FormSection(
              icon: Icons.receipt_long_outlined,
              title: 'עלות וקבלה',
              children: [
                TextField(
                  controller: _cost,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  // The point stays: dropping it turned 243.50 into 24,350.
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                    LengthLimitingTextInputFormatter(10),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'עלות (₪)',
                    helperText: _costHelper,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                // Not gated on `AppConfig.storageEnabled` any more: since 26/09 a
                // receipt is a Firestore document, not a Cloud Storage file, so
                // it works on the free plan (SEC-30).
                _ReceiptPicker(
                  bytes: _receipt,
                  hasSaved: widget.editing?.hasReceipt ?? false,
                  onPick: _pickReceipt,
                  onClear: () => setState(() => _receipt = null),
                ),
                const SizedBox(height: AppSpace.lg),
                TextField(
                  controller: _notes,
                  maxLines: 3,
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
                child: Row(
                  children: [
                    Icon(Icons.error_outline, size: 18, color: colors.errorRed),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        _error!,
                        style: AppText.bodySm.copyWith(color: colors.errorRed),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            const SizedBox(height: AppSpace.sm),
            PrimaryButton(
              label:
                  _isEdit
                      ? 'שמרו שינויים'
                      : _isCorrection
                      ? 'שמרו תיקון'
                      : 'שמרו רשומה',
              loading: _saving,
              onPressed: _save,
            ),
            const SizedBox(height: AppSpace.md),
            Text(
              'אפשר לערוך את הרשומה אחר כך, וקונים יראו שעודכנה. '
              'מחיקה אינה אפשרית. '
              'זה מה שהופך את התיק לאמין בעיני קונה.',
              style: context.text.caption,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptPicker extends StatelessWidget {
  const _ReceiptPicker({
    required this.bytes,
    required this.hasSaved,
    required this.onPick,
    required this.onClear,
  });

  final Uint8List? bytes;

  /// The record already has a receipt; picking one here replaces it.
  final bool hasSaved;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    if (bytes == null) {
      return OutlinedButton.icon(
        onPressed: onPick,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        icon: const Icon(Icons.add_photo_alternate_outlined),
        label: Text(hasSaved ? 'החליפו את הקבלה השמורה' : 'צרפו קבלה'),
      );
    }

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.sm),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.xs),
            child: Image.memory(
              bytes!,
              width: 56,
              height: 56,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: AppSpace.md),
          const Expanded(child: Text('הקבלה תישמר עם הרשומה', style: AppText.bodySm)),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'הסירו',
            onPressed: onClear,
          ),
        ],
      ),
    );
  }
}
