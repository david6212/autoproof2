import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/plate_formatter.dart';
import '../../../core/utils/validators.dart';
import '../../../data/sources/remote/gov_api_service.dart';
import '../../providers/analytics_provider.dart';
import '../../providers/gov_api_provider.dart';
import '../../widgets/brand_panel.dart';
import '../../widgets/app_card.dart';
import '../../widgets/gov_data_card_widget.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/plate_field.dart';
import '../../widgets/plate_scan_button.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/share_check_result.dart';
import '../../widgets/skeleton.dart';

/// Check any car, by its plate. No account, no listing, no ownership claim.
///
/// **This is the app's one capability that needs nothing from us.** Everything
/// else depends on somebody having published something: the feed needs
/// listings, the passport needs an owner, the reviews need a community. The
/// registry answers about every car on the road — and the moment a buyer
/// actually has a plate in front of them is standing at a viewing, or reading
/// somebody else's advert, neither of which starts in this app.
///
/// Until now the only way in was "הוסף רכב" in the garage, which asks the
/// reader to say the car is theirs. A buyer checking a stranger's car had to
/// lie to the form to get an answer.
///
/// **The plate is not stored.** Not in the cache (see `GovCache`), not in
/// analytics (`vehicleLookup()` takes no argument, deliberately), and not in
/// any document — a list of plates somebody checked is exactly the kind of
/// record this app has refused to keep.
class CheckPlateScreen extends ConsumerStatefulWidget {
  const CheckPlateScreen({super.key, this.initialPlate,
      this.autoCheck = false,
      this.scanned = false});

  /// Prefilled when the reader arrives from somewhere that already has a
  /// number — the plate typed on Home, for instance.
  final String? initialPlate;

  /// Ask the registry straight away. Home's plate is the question already
  /// asked; making the reader press "בדקו" a second time would be a step that
  /// does nothing.
  final bool autoCheck;

  /// The number came from the camera, so the reader is asked to compare it
  /// with the plate.
  final bool scanned;

  @override
  ConsumerState<CheckPlateScreen> createState() => _CheckPlateScreenState();
}

class _CheckPlateScreenState extends ConsumerState<CheckPlateScreen> {
  late final TextEditingController _plate = TextEditingController(
      text: PlateFormatter.asTyped(widget.initialPlate ?? ''));

  @override
  void initState() {
    super.initState();
    if (widget.autoCheck && (widget.initialPlate ?? '').isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _check();
      });
    }
  }

  /// The plate actually submitted, which is what the result is keyed on. Kept
  /// apart from the field so editing the number does not silently change what
  /// the card below is describing.
  String? _asked;

  /// What the camera read, kept to know whether [_asked] is still that number.
  late String? _scanned = widget.scanned ? widget.initialPlate : null;
  String? _error;

  @override
  void dispose() {
    _plate.dispose();
    super.dispose();
  }

  void _useScan(String digits) {
    _plate.text = PlateFormatter.asTyped(digits);
    _scanned = digits;
    _check();
  }

  void _check() {
    FocusScope.of(context).unfocus();
    // The field holds the plate as printed, dashes and all; the registry is
    // asked about the digits.
    final digits = PlateFormatter.digitsOnly(_plate.text);
    final error = Validators.plate(digits);
    // The provider remembers a failure like any other answer, so pressing the
    // button again after an outage would only show the old failure again.
    if (error == null && ref.read(govDataForPlateProvider(digits)).hasError) {
      ref.invalidate(govDataForPlateProvider(digits));
    }
    setState(() {
      _error = error;
      _asked = error == null ? digits : null;
    });
    if (error == null) ref.read(analyticsHelperProvider).vehicleLookup();
  }

  @override
  Widget build(BuildContext context) {
    final asked = _asked;

    return Scaffold(
      appBar: AppBar(
        // Also reached from a bare link, with nothing behind it to go back to.
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('בדיקת רכב'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: [
            _AskPanel(
              brand: asked == null,
              child: Builder(builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The introduction makes way once there is an answer: what
                  // was asked for is further down the same page.
                  if (asked == null) ...[
                    Text('מה רשום על הרכב?',
                        style:
                            AppText.h2.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      'הקלידו מספר רישוי ותראו מה רשום במרשם הרכב — גם אם '
                      'הרכב לא מפורסם כאן ולא שייך לכם.',
                      style: context.text.bodyMuted,
                    ),
                    const SizedBox(height: AppSpace.lg),
                  ],
                  PlateField(
                    controller: _plate,
                    // Not once there is an answer: the panel changes, the field is
                    // rebuilt, and the keyboard would come up over the result.
                    autofocus: widget.initialPlate == null && asked == null,
                    errorText: _error,
                    onSubmitted: (_) => _check(),
                  ),
                  const SizedBox(height: AppSpace.md),
                  PrimaryButton(label: 'בדקו', onPressed: _check),
                  if (PlateScanButton.supported) ...[
                    const SizedBox(height: AppSpace.sm),
                    PlateScanButton(onPlate: _useScan),
                  ],
                  const SizedBox(height: AppSpace.md),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lock_outline,
                          size: 15, color: context.colors.tealText2),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'מספר הרישוי משמש לשאילתה אחת מול המרשם ואינו נשמר '
                          '— לא אצלנו ולא במכשיר.',
                          style: context.text.caption,
                        ),
                      ),
                    ],
                  ),
                ],
              )),
            ),
            if (asked != null) ...[
              const SizedBox(height: AppSpace.lg),
              if (asked == _scanned) ...[
                const _CompareNote(),
                const SizedBox(height: AppSpace.md),
              ],
              _Result(plate: asked),
            ],
          ],
        ),
      ),
    );
  }
}

/// A camera can take a 3 for an 8, and the answer would then be about another
/// car with nothing on the page to say so.
class _CompareNote extends StatelessWidget {
  const _CompareNote();

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.photo_camera_outlined,
              size: 18, color: context.colors.tealText2),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              'המספר נקרא מהמצלמה. ודאו שהוא זהה למה שכתוב על הלוחית, ואם לא '
              '— תקנו אותו למעלה.',
              style: context.text.bodySmMuted,
            ),
          ),
        ],
      );
}

/// Where the number is typed. The brand panel while it is the question; once
/// there is an answer the registry's own panel takes the green, and this steps
/// back to a plain card so the page never has two.
class _AskPanel extends StatelessWidget {
  const _AskPanel({required this.brand, required this.child});

  final bool brand;
  final Widget child;

  @override
  Widget build(BuildContext context) => brand
      ? BrandPanel(
          padding: const EdgeInsets.all(AppSpace.lg + AppSpace.xs),
          child: child,
        )
      : AppCard(radius: AppRadius.xxl, child: child);
}

class _Result extends ConsumerWidget {
  const _Result({required this.plate});

  final String plate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(govDataForPlateProvider(plate));

    return result.when(
      loading: () => const _Loading(),
      // A plate the registry has never heard of is an answer, and a different
      // one from "the registry did not reply". The provider already separates
      // them; this shows the difference rather than flattening it.
      error: (e, _) => _Note(
        icon: Icons.cloud_off,
        title: e is GovApiException && e.kind == GovApiErrorKind.notFound
            ? 'המספר לא נמצא במרשם'
            : 'לא הצלחנו להגיע למרשם כרגע',
        body: e is GovApiException
            ? e.message
            : 'בדקו את החיבור לאינטרנט ונסו שוב.',
        onRetry: () => ref.invalidate(govDataForPlateProvider(plate)),
      ),
      data: (data) {
        if (data == null) {
          return const _Note(
            icon: Icons.search_off,
            title: 'המספר לא נמצא במרשם',
            body: 'ייתכן שהוקלד מספר שגוי, או שהרכב אינו במרשם הפעיל.',
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GovDataCard(data: data),
            const SizedBox(height: AppSpace.lg),
            // Most people check a car for somebody else — a partner, a
            // brother, the friend who knows engines. Forwarding the answer is
            // the natural next move, and the message carries its own source
            // and its own limits because it travels without this screen.
            ShareCheckResult(
              data: data,
              plate: plate,
              onShared: () => ref.read(analyticsHelperProvider).checkShared(),
            ),
            const SizedBox(height: AppSpace.lg),
            // The obvious next step, and the honest one: the app cannot tell
            // whether this car is any good — it can hand the reader the
            // records and the people who look at cars for a living.
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const IconTile(icon: Icons.engineering_outlined),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Text('מה עכשיו?',
                            style: AppText.title
                                .copyWith(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    'הנתונים כאן הם מה שהמרשם רשם, ולא בדיקה של הרכב עצמו. '
                    'לפני קנייה כדאי לבדוק אותו פיזית.',
                    style: context.text.bodySmMuted,
                  ),
                  const SizedBox(height: AppSpace.md),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('מכוני בדיקה מורשים'),
                    // The screen takes a listing id to pre-fill an area; there
                    // is no listing here, and it already treats an unknown id
                    // as "no area", which is the right behaviour for a plate
                    // somebody typed in off the street.
                    onPressed: () => context.push('/inspectors/-'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The shape of the answer while it is on its way.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'בודקים במרשם הרכב',
      child: const Column(
        children: [
          Skeleton(
              width: double.infinity, height: 150, radius: AppRadius.xxl),
          SizedBox(height: AppSpace.md),
          Skeleton(width: double.infinity, height: 54, radius: AppRadius.lg),
          SizedBox(height: AppSpace.md),
          Skeleton(width: double.infinity, height: 76, radius: AppRadius.xl),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.title,
    required this.body,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: [
          HeroIcon(icon: icon, size: 60),
          const SizedBox(height: AppSpace.lg),
          Text(title,
              style: AppText.title.copyWith(fontWeight: FontWeight.w800),
              textAlign: TextAlign.center),
          const SizedBox(height: AppSpace.xs),
          Text(body,
              style: context.text.bodySmMuted, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: AppSpace.md),
            OutlinedButton(onPressed: onRetry, child: const Text('נסו שוב')),
          ],
          const SizedBox(height: AppSpace.md),
          Text(AppStrings.registrySourceNote,
              style: context.text.micro, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
