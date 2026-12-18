import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
// `show`, because intl exports a TextDirection of its own that shadows
// Flutter's and breaks every TextDirection.ltr in this file.
import 'package:intl/intl.dart' show NumberFormat;

import '../../../app/router.dart' show popOrHome;
import '../../../core/constants/app_config.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/utils/listing_photo.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../core/utils/thousands_input_formatter.dart';
import '../../../data/models/car_model.dart';
import '../../../data/models/gov_data_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../providers/create_listing_provider.dart';
import '../../providers/vehicle_provider.dart';
import '../../providers/seller_verification_provider.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/app_card.dart';
import '../../widgets/step_progress_widget.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_dimens.dart';
import '../../widgets/form_section.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/listing_fields.dart';

class CreateListingScreen extends ConsumerWidget {
  const CreateListingScreen({super.key});

  /// Short names for the progress bar, in step order. The review's "עריכה"
  /// buttons send the seller back to these same steps.
  static const _stepNames = ['הרכב', 'מחיר ופרטים', 'תמונות', 'סקירה'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(createListingControllerProvider);
    final car = ref.watch(sellerVerificationControllerProvider).carData;

    // Once published, show the success screen.
    if (state.publishedId != null) {
      return _PublishedScreen(
        onDone: () {
          ref.read(createListingControllerProvider.notifier).reset();
          context.go('/seller/listing');
        },
        onDocument: () async {
          final repo = ref.read(carRepositoryProvider);
          final published = await repo.getCarById(state.publishedId!);
          if (published == null) return;
          final vehicleId = await ref.read(documentListingProvider)(published);
          if (vehicleId == null || !context.mounted) return;
          ref.read(createListingControllerProvider.notifier).reset();
          context.go('/vehicle/$vehicleId');
        },
      );
    }

    // One control, two meanings, and the order matters: inside the flow it
    // steps back, and at the first step it leaves. Before this, step 1 had
    // whatever Flutter decided to draw — a back arrow when the screen had
    // been pushed, and nothing at all when it was reached from a tab. A
    // publish form with no way out is a trap, and the way out of a listing
    // form is the listings.
    final onFirstStep = state.step == 0;

    final scaffold = Scaffold(
      appBar: AppBar(
        title: const Text('פרסום מודעה'),
        leading: IconButton(
          icon: Icon(onFirstStep ? Icons.close : Icons.arrow_back),
          tooltip: onFirstStep ? 'חזרה לרכבים למכירה' : 'שלב קודם',
          onPressed:
              onFirstStep
                  ? () => popOrHome(context)
                  : () =>
                      ref.read(createListingControllerProvider.notifier).back(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: StepProgress(
                current: state.step + 1,
                total: 4,
                label: _stepNames[state.step.clamp(0, 3)],
              ),
            ),
            Expanded(
              // The car is looked up inside step 1 now, so every later step
              // can count on it. Before, three verification screens ran first
              // and this screen simply refused to open without them.
              child: switch (state.step) {
                0 => const _StepCar(),
                1 when car != null => _StepDetails(car: car),
                2 when car != null => const _StepPhotos(),
                _ when car != null => _StepReview(car: car),
                // Only reachable if the car was cleared while deeper in the
                // flow. Sending them back beats an empty screen.
                _ => const _StepCar(),
              },
            ),
          ],
        ),
      ),
    );

    return PopScope(
      // The system back gesture follows the same rule, so it cannot skip past
      // three filled-in steps in one swipe.
      canPop: onFirstStep,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(createListingControllerProvider.notifier).back();
      },
      child: scaffold,
    );
  }
}

// ---------------- Step 1: The car ----------------

/// Who is selling, which car, and what buyers will call the seller.
///
/// This one screen replaces three: "מי אתה?", "אימות בעלות" and the success
/// page that only said the first two went well. They were three screens
/// because they were built as a separate verification flow, and the seam
/// stayed visible: the seller crossed two progress bars, both counting
/// "step 1 of 3", to reach a form that had not started yet.
///
/// The order inside is not arbitrary. The role comes first because it decides
/// what the plate check means — a private seller has to be the registered
/// owner, an agent or a dealer does not — and asking afterwards would mean
/// running the check against a rule the seller had not chosen yet.
class _StepCar extends ConsumerStatefulWidget {
  const _StepCar();

  @override
  ConsumerState<_StepCar> createState() => _StepCarState();
}

class _StepCarState extends ConsumerState<_StepCar> {
  final _plate = TextEditingController();
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: ref.read(sellerVerificationControllerProvider).name,
    );
  }

  @override
  void dispose() {
    _plate.dispose();
    _name.dispose();
    super.dispose();
  }

  void _verify() {
    FocusScope.of(context).unfocus();
    ref
        .read(sellerVerificationControllerProvider.notifier)
        .verifyPlate(_plate.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(sellerVerificationControllerProvider);
    final user = ref.watch(currentUserModelProvider).valueOrNull;
    final notifier = ref.read(sellerVerificationControllerProvider.notifier);

    // A returning seller was named once and does not get asked again.
    final needsName = user == null || !user.verified;
    final car = v.carData;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _StepTitle(
                  'הרכב שלכם',
                  subtitle:
                      'נמשוך את הפרטים ממרשם הרכב כדי שלא תצטרך להקליד אותם',
                ),
                if (needsName) ...[
                  Text('אני מוכר בתור', style: context.text.caption),
                  const SizedBox(height: 8),
                  _RoleRow(
                    selected: v.sellerType,
                    // Locked once the registry answered: the check that just
                    // passed was run against this answer.
                    enabled: car == null,
                    onChanged: notifier.setSellerType,
                  ),
                  const SizedBox(height: 16),
                ],
                TextField(
                  controller: _plate,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  enabled: car == null,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 3,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(8),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'מספר רישוי',
                    hintText: '12345678',
                    hintTextDirection: TextDirection.ltr,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'מספר הרישוי לא מוצג לקונים — הם רואים כוכביות',
                  style: context.text.bodySmMuted,
                ),
                if (v.error != null) ...[
                  const SizedBox(height: 12),
                  _InlineError(message: v.error!),
                ],
                if (car != null) ...[
                  const SizedBox(height: 16),
                  _ReadOnlyCarCard(car: car),
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () {
                        _plate.clear();
                        notifier.reset();
                      },
                      child: const Text('זה לא הרכב שלי'),
                    ),
                  ),
                ],
                if (needsName) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (val) {
                      notifier.setName(val);
                      setState(() {});
                    },
                    decoration: const InputDecoration(
                      labelText: 'השם שלכם',
                      hintText: 'למשל: דוד',
                    ),
                  ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        _BottomBar(
          label: car == null ? 'בדקו במרשם' : 'המשיכו',
          loading: v.loading,
          onPressed:
              car == null
                  ? (_plate.text.trim().length >= 5 ? _verify : null)
                  : (ref
                          .read(createListingControllerProvider.notifier)
                          .carValid(needsName: needsName)
                      ? () =>
                          ref
                              .read(createListingControllerProvider.notifier)
                              .next()
                      : null),
        ),
      ],
    );
  }
}

/// The three sellers this app knows about, as one row.
///
/// Three full-width cards down a screen of their own was the old shape, and it
/// read as a decision with weight. It is one line of context about who is
/// typing, and it belongs above the plate rather than instead of it.
class _RoleRow extends StatelessWidget {
  const _RoleRow({
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final SellerType selected;
  final bool enabled;
  final ValueChanged<SellerType> onChanged;

  static const _labels = <SellerType, String>{
    SellerType.private: 'בעלים פרטי',
    SellerType.agent: 'סוכן',
    SellerType.dealer: 'סוחר',
  };

  static const _icons = <SellerType, IconData>{
    SellerType.private: Icons.person_outline_rounded,
    SellerType.agent: Icons.handshake_outlined,
    SellerType.dealer: Icons.storefront_outlined,
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final entry in _labels.entries) ...[
          Expanded(
            // Semantics: a bare GestureDetector said neither "button" nor
            // which role was chosen.
            child: Semantics(
              button: true,
              selected: selected == entry.key,
              enabled: enabled,
              child: GestureDetector(
                onTap: enabled ? () => onChanged(entry.key) : null,
                child: AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  color:
                      selected == entry.key ? context.colors.tealLight : null,
                  borderColor:
                      selected == entry.key
                          ? context.colors.tealFill
                          : context.colors.cardBorder,
                  borderWidth: selected == entry.key ? 2 : 1,
                  child: Column(
                    children: [
                      Icon(
                        _icons[entry.key],
                        size: 22,
                        color:
                            selected == entry.key
                                ? context.colors.tealText2
                                : context.colors.textMuted,
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        entry.value,
                        textAlign: TextAlign.center,
                        style: AppText.bodySm.copyWith(
                          fontWeight:
                              selected == entry.key
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                          color: enabled ? null : context.colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (entry.key != SellerType.dealer) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

/// A failed check, said in place rather than in a snackbar that leaves.
class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colors.errorBg,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: context.colors.errorRed, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: AppText.bodySm.copyWith(color: context.colors.errorRed),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Step 3: Photos ----------------

class _StepPhotos extends ConsumerWidget {
  const _StepPhotos();

  Future<void> _pick(WidgetRef ref) async {
    final picker = ImagePicker();
    // Shrunk at the source; `ListingPhoto.prepare` makes sure of it on upload.
    final picked = await picker.pickMultiImage(
      maxWidth: ListingPhoto.maxDimension.toDouble(),
      maxHeight: ListingPhoto.maxDimension.toDouble(),
      imageQuality: ListingPhoto.quality,
    );
    if (picked.isNotEmpty) {
      ref.read(createListingControllerProvider.notifier).addPhotos(picked);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photos = ref.watch(createListingControllerProvider).photos;
    final notifier = ref.read(createListingControllerProvider.notifier);

    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // One title style across the four steps ([_StepTitle]).
                const _StepTitle('תמונות של הרכב'),
                // The app stars out the plate everywhere it prints it. A photo
                // it cannot read defeats that in one tap, and the seller is
                // the only one who can decide what to do about it.
                // Only where a photo can be added: a warning about photos on a
                // step that cannot take one is noise.
                if (AppConfig.storageEnabled) ...[
                  Text(
                    'אם מספר הרישוי נראה בתמונה — הוא גלוי לכל מי שרואה את המודעה',
                    style: context.text.bodySmMuted,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'עד 12 תמונות. הראשונה תשמש כתמונת השער.',
                    style: TextStyle(color: context.colors.textMuted),
                  ),
                ] else ...[
                  const SizedBox(height: AppSpace.md),
                  // Said here rather than discovered after publishing. The
                  // upload has been failing silently since before the
                  // passport work: the listing went up photoless and nobody
                  // was told why. A card rather than a grey line, because it
                  // is the whole content of this step while it lasts.
                  AppCard(
                    child: Row(
                      children: [
                        const IconTile(
                          icon: Icons.photo_library_outlined,
                          tone: IconTileTone.neutral,
                          size: 44,
                        ),
                        const SizedBox(width: AppSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'העלאת תמונות אינה זמינה כרגע',
                                style: AppText.body.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'אפשר לפרסם את המודעה ולהוסיף תמונות כשהיא '
                                'תיפתח.',
                                style: context.text.bodySmMuted,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // No picker while there is nowhere to put a photo. The tile
                // was still here under the line saying uploads are
                // unavailable: a seller picked six pictures, watched the
                // thumbnails appear, published, and got a listing with none —
                // `CreateListingController` swallows the upload failure on
                // purpose so the listing itself survives.
                //
                // Removing the tile means `photos` can never fill, so the
                // "המשך" gate below had to move with it. Requiring photos
                // to continue, when the only way to add one does nothing, is
                // a dead end in the middle of the app's main action.
                if (AppConfig.storageEnabled)
                  Expanded(
                    child: GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                      itemCount: photos.length + 1,
                      itemBuilder: (context, i) {
                        if (i == photos.length) {
                          return _AddTile(onTap: () => _pick(ref));
                        }
                        return _PhotoThumb(
                          file: photos[i],
                          isCover: i == 0,
                          onRemove: () => notifier.removePhoto(i),
                        );
                      },
                    ),
                  )
                else
                  const Spacer(),
              ],
            ),
          ),
        ),
        _BottomBar(
          label: 'המשיכו',
          onPressed:
              !AppConfig.storageEnabled || photos.isNotEmpty
                  ? () => notifier.next()
                  : null,
        ),
      ],
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Container(
        decoration: BoxDecoration(
          color: context.colors.tealLight,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: context.colors.tealFill, width: 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.add_a_photo_outlined,
              size: 26,
              color: context.colors.tealText2,
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              'הוסיפו',
              style: AppText.bodySm.copyWith(
                color: context.colors.tealText2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb({
    required this.file,
    required this.isCover,
    required this.onRemove,
  });

  final XFile file;
  final bool isCover;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List>(
            future: file.readAsBytes(),
            builder: (context, snap) {
              if (!snap.hasData) {
                return Container(color: context.colors.cardBorder);
              }
              return Image.memory(snap.data!, fit: BoxFit.cover);
            },
          ),
          if (isCover)
            PositionedDirectional(
              bottom: AppSpace.xs,
              start: AppSpace.xs,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: context.colors.tealFill,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Text(
                  'שער',
                  style: TextStyle(
                    color: context.colors.onBrand,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          // An IconButton, not a 24px GestureDetector: a real touch target,
          // and a name for a screen reader.
          Positioned(
            top: 0,
            left: 0,
            child: IconButton(
              tooltip: 'הסירו תמונה',
              onPressed: onRemove,
              icon: CircleAvatar(
                radius: 13,
                backgroundColor: Colors.black54,
                child: Icon(
                  Icons.close,
                  size: 15,
                  color: context.colors.onBrand,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Step 2: Price & details ----------------

class _StepDetails extends ConsumerStatefulWidget {
  const _StepDetails({required this.car});
  final GovData car;

  @override
  ConsumerState<_StepDetails> createState() => _StepDetailsState();
}

class _StepDetailsState extends ConsumerState<_StepDetails> {
  static final _kmFmt = NumberFormat('#,###', 'en');

  late final TextEditingController _price;
  late final TextEditingController _km;
  late final TextEditingController _reason;
  late final TextEditingController _description;

  String? _area;

  @override
  void initState() {
    super.initState();
    final s = ref.read(createListingControllerProvider);
    _price = TextEditingController(
      text: ThousandsInputFormatter.format(s.price),
    );
    _km = TextEditingController(text: ThousandsInputFormatter.format(s.km));
    _reason = TextEditingController(text: s.reason);
    _description = TextEditingController(text: s.description);
    _area = s.area.isEmpty ? null : s.area;
  }

  @override
  void dispose() {
    _price.dispose();
    _km.dispose();
    _reason.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.read(createListingControllerProvider.notifier);
    final car = widget.car;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Step 2 was the only step without a title, so the flow read
                // as "add photos" → a form with no name → "review".
                const _StepTitle('פרטי הרכב'),
                _ReadOnlyCarCard(car: car),
                const SizedBox(height: AppSpace.lg),
                FormSection(
                  icon: Icons.sell_outlined,
                  title: 'מחיר וקילומטראז\'',
                  children: [
                    TextField(
                      controller: _price,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [ThousandsInputFormatter()],
                      onChanged: (v) {
                        notifier.setPrice(v);
                        setState(() {});
                      },
                      decoration: const InputDecoration(
                        labelText: 'מחיר',
                        hintText: '95,000',
                        suffixText: '₪',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _km,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [ThousandsInputFormatter()],
                      onChanged: (v) {
                        notifier.setKm(v);
                        setState(() {});
                      },
                      decoration: const InputDecoration(
                        labelText: 'קילומטראז\'',
                        hintText: '45,000',
                        suffixText: 'ק"מ',
                      ),
                    ),
                    // The official reading is offered as context, and deliberately
                    // NOT filled in. It is the number the app cross-checks the
                    // listing against, so pre-filling it would hand the seller a
                    // value that passes our own check by construction — and it is
                    // stale by design, since the car has been driven since the
                    // test. Shown, so nobody has to look it up; typed, so the
                    // number in the listing is one a person stood behind.
                    if ((car.lastTestKm ?? 0) > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        'בטסט האחרון נרשמו ${_kmFmt.format(car.lastTestKm)} ק"מ',
                        style: context.text.bodySmMuted,
                      ),
                    ],
                    const SizedBox(height: 12),
                    HandField(
                      value: ref.watch(createListingControllerProvider).hand,
                      onChanged: (v) {
                        if (v != null) notifier.setHand(v);
                        setState(() {});
                      },
                    ),
                  ],
                ),
                FormSection(
                  icon: Icons.notes_rounded,
                  title: 'אזור ותיאור',
                  children: [
                    AreaField(
                      value: _area,
                      onChanged: (v) {
                        setState(() => _area = v);
                        notifier.setArea(v ?? '');
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _description,
                      maxLines: 4,
                      maxLength: 600,
                      onChanged: notifier.setDescription,
                      decoration: const InputDecoration(
                        labelText: 'כמה מילים על הרכב',
                        hintText:
                            'למשל: רכב שמור, טופל תמיד במוסך מורשה, ללא תאונות, צמיגים חדשים…',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _reason,
                      maxLines: 3,
                      onChanged: notifier.setReason,
                      decoration: const InputDecoration(
                        labelText: 'סיבת המכירה',
                        hintText: 'למשל: עוברים לרכב גדול יותר',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _BottomBar(
          label: 'המשיכו',
          // Every field above calls setState (and `hand` is watched), so
          // this line follows the form as it fills in.
          note: _missingNote(notifier.missingDetails),
          onPressed: notifier.detailsValid ? () => notifier.next() : null,
        ),
      ],
    );
  }
}

class _ReadOnlyCarCard extends StatelessWidget {
  const _ReadOnlyCarCard({required this.car});
  final GovData car;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: context.colors.tealLight,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        children: [
          // The car is from the registry and cannot be edited — the lock
          // says so; the tile makes it the card's anchor.
          const IconTile(icon: Icons.lock_outline_rounded, size: 44),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  car.title,
                  style: AppText.title.copyWith(
                    fontWeight: FontWeight.w800,
                    color: context.colors.tealText,
                  ),
                ),
                Text(
                  '${car.year} · ${car.fuelType} · ${AppStrings.verifiedSellerBadge}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.colors.tealText2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- Step 4: Publish ----------------

class _StepReview extends ConsumerWidget {
  const _StepReview({required this.car});
  final GovData car;

  static final _fmt = NumberFormat('#,###', 'en');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(createListingControllerProvider);
    final notifier = ref.read(createListingControllerProvider.notifier);
    final user = ref.watch(currentUserModelProvider).valueOrNull;
    final signedIn = ref.watch(authStateProvider).valueOrNull != null;
    final needsPhone = user != null && !user.hasPhone;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _StepTitle(
                  'סקירה ואישור',
                  subtitle: 'בדקו את הפרטים לפני הפרסום. אפשר לחזור ולתקן כל חלק.',
                ),
                // Three cards, one per step that filled them, each with its
                // way back. It was one card of eight rows and no way to fix a
                // typo except the back arrow, twice, past the photos.
                _ReviewSection(
                  title: 'הרכב',
                  // The car itself comes from the registry; going back to it
                  // is how a seller who checked the wrong plate starts over.
                  onEdit: () => notifier.goTo(0),
                  rows: [
                    ('דגם', car.title),
                    ('שנה', '${car.year}'),
                    if (car.fuelType.isNotEmpty) ('דלק', car.fuelType),
                  ],
                ),
                _ReviewSection(
                  title: 'מחיר ופרטים',
                  onEdit: () => notifier.goTo(1),
                  rows: [
                    (
                      'מחיר',
                      MoneyFormatter.format(double.tryParse(s.price) ?? 0),
                    ),
                    (
                      'קילומטראז\'',
                      '${_fmt.format(int.tryParse(s.km) ?? 0)} ק"מ',
                    ),
                    ('יד', 'יד ${s.hand ?? ''}'),
                    ('אזור', s.area),
                    if (s.description.isNotEmpty) ('על הרכב', s.description),
                    if (s.reason.isNotEmpty) ('סיבת המכירה', s.reason),
                  ],
                ),
                _ReviewSection(
                  title: 'תמונות',
                  onEdit: () => notifier.goTo(2),
                  rows: [
                    (
                      'תמונות',
                      !AppConfig.storageEnabled
                          // "0" read as something the seller forgot.
                          ? 'יתווספו כשהעלאת תמונות תיפתח'
                          : s.photos.isEmpty
                          ? 'בלי תמונות'
                          : s.photos.length == 1
                          ? 'תמונה אחת'
                          : '${s.photos.length} תמונות',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(AppSpace.md),
                  decoration: BoxDecoration(
                    color: context.colors.tealLight,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Row(
                    children: [
                      // The badge's own shield, so the note shows the mark it
                      // describes. tealText2: teal on tealLight is a dim icon.
                      Icon(
                        Icons.verified_user,
                        color: context.colors.tealText2,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'תג "נתונים ממרשם הרכב" והסיווג שבחרתם יוצגו במודעה',
                          style: TextStyle(
                            color: context.colors.tealText2,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (s.error != null) ...[
                  const SizedBox(height: 12),
                  _InlineError(message: s.error!),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        _BottomBar(
          // In the bar, by the button it explains — it used to float loose
          // between the scrolling cards and the bar.
          note:
              !signedIn
                  ? 'המודעה נשמרת על חשבון, כדי שתוכלו לערוך אותה, לקבל הודעות '
                      'ולהסיר אותה כשהרכב נמכר. מה שמילאתם עד כאן נשמר.'
                  : needsPhone
                  ? 'לפני הפרסום נאמת מספר טלפון. הוא לא מוצג במודעה — הוא מה '
                      'שמונע ממודעות אנונימיות להתפרסם.'
                  : null,
          // A phone is required to publish and always was. It used to be
          // demanded before the seller had seen a single screen of their own
          // listing; here the reason for it is on the screen above.
          label:
              !signedIn
                  ? 'התחברות ופרסום'
                  : (needsPhone ? 'אימות טלפון ופרסום' : 'פרסמו מודעה'),
          loading: s.publishing,
          onPressed: () async {
            // Both of these are the same idea as the phone gate: ask at the
            // end, on the screen that shows what the answer buys. Neither
            // loses the draft — the controller outlives the trip.
            if (!signedIn) {
              context.push('/login');
              return;
            }
            if (needsPhone) {
              context.push('/verify/phone');
              return;
            }
            // A reading below the last official test is usually a typo and
            // occasionally worse. Either way the seller gets to see the two
            // numbers before the listing goes out.
            final warning = notifier.kmWarning;
            if (warning != null && !await _confirmKm(context, warning)) {
              return;
            }
            notifier.publish();
          },
        ),
      ],
    );
  }

  /// Shows the mismatch and asks whether to go ahead. Returns false if the
  /// seller backs out to fix the number.
  Future<bool> _confirmKm(BuildContext context, String warning) async {
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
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
}

/// One part of the review: a heading, the rows that step filled in, and the
/// way back to it.
class _ReviewSection extends StatelessWidget {
  const _ReviewSection({
    required this.title,
    required this.rows,
    required this.onEdit,
  });

  final String title;
  final List<(String, String)> rows;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: AppCard(
        padding: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: AppText.body.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('עריכה'),
                  ),
                ],
              ),
            ),
            for (final (i, (label, value)) in rows.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                  color: context.colors.cardBorder,
                ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // No colon: the divider and the alignment already
                    // separate the two.
                    SizedBox(
                      width: 92,
                      child: Text(label, style: context.text.caption),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        value,
                        style: AppText.bodySm.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }
}

// ---------------- Success ----------------

class _PublishedScreen extends StatefulWidget {
  const _PublishedScreen({required this.onDone, required this.onDocument});
  final VoidCallback onDone;
  final Future<void> Function() onDocument;

  @override
  State<_PublishedScreen> createState() => _PublishedScreenState();
}

class _PublishedScreenState extends State<_PublishedScreen> {
  bool _working = false;

  Future<void> _document() async {
    setState(() => _working = true);
    await widget.onDocument();
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // The bare mark, not `check_circle` — a filled ring inside a
              // filled ring was two circles saying the same thing.
              const HeroIcon(icon: Icons.check_rounded),
              const SizedBox(height: AppSpace.xl),
              Text(
                'המודעה פורסמה!',
                style: AppText.h1.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'הרכב שלכם זמין כעת לקונים ב-BonnetCheck',
                textAlign: TextAlign.center,
                style: context.text.bodySmMuted,
              ),
              const SizedBox(height: 24),
              // No view/save/message counters here. There were three zeros,
              // and nothing in the app has ever counted views or saves — they
              // were never going to move. "המודעה שלי" shows the real ones.
              // Offered here rather than buried in the passport, because this
              // is the moment a seller is thinking about what makes their car
              // worth the asking price — and a documented history is the one
              // thing on the listing they can still add to.
              SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  label: 'תעדו את הטיפולים שעשיתם',
                  loading: _working,
                  onPressed: _document,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'קונים רואים רכב מתועד אחרת. אפשר גם מאוחר יותר.',
                textAlign: TextAlign.center,
                style: context.text.caption,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _working ? null : widget.onDone,
                  child: const Text('למודעה שלי'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- Shared step title ----------------

/// The one title style for all four steps. They had been h3 and lighter than
/// every other screen after the 12/2026 redesign; the step bar above says
/// where you are, this says what the step is for.
class _StepTitle extends StatelessWidget {
  const _StepTitle(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppText.h2.copyWith(fontWeight: FontWeight.w800)),
          if (subtitle != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(subtitle!, style: context.text.bodySmMuted),
          ],
        ],
      ),
    );
  }
}

// ---------------- Shared bottom bar ----------------

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.note,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  /// Said right above the button — why it is greyed out, for one.
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(top: BorderSide(color: context.colors.cardBorder)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (note != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: context.colors.textMuted,
                  ),
                ),
                const SizedBox(width: AppSpace.xs),
                Expanded(child: Text(note!, style: context.text.bodySmMuted)),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          PrimaryButton(label: label, loading: loading, onPressed: onPressed),
        ],
      ),
    );
  }
}

/// "כדי להמשיך, מלאו מחיר, יד ואזור" — or null once nothing is missing.
///
/// Hebrew joins the last item with a prefixed ו rather than a separate "and".
String? _missingNote(List<String> missing) {
  if (missing.isEmpty) return null;
  final list =
      missing.length == 1
          ? missing.single
          : '${missing.sublist(0, missing.length - 1).join(', ')} '
              'ו${missing.last}';
  return 'כדי להמשיך, מלאו $list';
}
