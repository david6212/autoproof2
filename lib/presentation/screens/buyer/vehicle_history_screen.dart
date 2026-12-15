import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../data/models/car_model.dart';
import '../../../data/models/gov_data_model.dart';
import '../../../data/sources/remote/gov_api_service.dart';
import '../../providers/analytics_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cars_provider.dart';
import '../../providers/gov_api_provider.dart';
import '../../widgets/app_card.dart';
import '../../widgets/garage/flow_parts.dart';
import '../../widgets/gov_data_card_widget.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/plate_text.dart';
import '../../widgets/registry_refresh_card.dart';
import '../../widgets/skeleton.dart';

/// The official registry record behind one listing.
///
/// This screen used to ask the reader to type a plate, and arrived with the
/// listing's plate already filled in — which meant a listing handed its plate
/// to every visitor who tapped through, and put it in the address bar on the
/// way. Sellers tape over the plate before photographing a car; an app that
/// prints the number on the next screen has overruled them.
///
/// So it now takes the car's id and shows the registry's answer the listing
/// stored — **with the date it was taken**. The listing page always said when;
/// this screen showed the same stored answer with no date, which is the claim
/// of a live one.
class VehicleHistoryScreen extends ConsumerStatefulWidget {
  const VehicleHistoryScreen({super.key, required this.carId});

  /// The listing's document id — not its plate.
  final String carId;

  @override
  ConsumerState<VehicleHistoryScreen> createState() =>
      _VehicleHistoryScreenState();
}

class _VehicleHistoryScreenState extends ConsumerState<VehicleHistoryScreen> {
  /// The plate already looked up, so a rebuild does not re-query the registry.
  String? _searched;

  void _lookup(String plate) {
    if (_searched == plate) return;
    _searched = plate;
    ref.read(analyticsHelperProvider).vehicleLookup();
    ref.read(govLookupControllerProvider.notifier).search(plate);
  }

  @override
  Widget build(BuildContext context) {
    final carAsync = ref.watch(carByIdProvider(widget.carId));
    final result = ref.watch(govLookupControllerProvider);
    final uid = ref.watch(authStateProvider).valueOrNull?.uid;

    final car = carAsync.valueOrNull;
    // The listing carries the registry's answer now; the plate is not in the
    // public document for anyone to look up with. A listing published before
    // that change still has one, and the live lookup below is its fallback.
    final stored = car?.govSnapshot;
    final plate = car?.plate ?? '';
    if (stored == null && plate.isNotEmpty) {
      // Fired from build because the plate only arrives with the car, and
      // waiting for a second frame would show an empty screen first.
      WidgetsBinding.instance.addPostFrameCallback((_) => _lookup(plate));
    }

    // The seller looking at their own listing already knows the number, and
    // hiding it from them would read as the app not trusting them with it.
    final isOwner = uid != null && car?.sellerId == uid;

    final Widget body;
    if (carAsync.hasError) {
      body = _Problem(
        title: 'לא הצלחנו לטעון את המודעה',
        body: 'בדקו את החיבור לאינטרנט ונסו שוב.',
        onRetry: () => ref.invalidate(carByIdProvider(widget.carId)),
      );
    } else if (carAsync.isLoading ||
        (stored == null && plate.isNotEmpty && result.isLoading)) {
      body = const _Loading();
    } else if (car == null) {
      body = const FlowMessage(
        icon: Icons.directions_car_outlined,
        title: 'המודעה כבר לא קיימת',
        body: 'ייתכן שהרכב נמכר או שהמוכר הסיר את המודעה.',
      );
    } else if (stored != null) {
      body = _Record(
        car: car,
        data: GovData.fromSnapshot(stored),
        isOwner: isOwner,
        checkedAt: car.govCheckedAt,
      );
    } else {
      body = result.when(
        loading: () => const _Loading(),
        data:
            (data) =>
                data == null
                    ? const FlowMessage(
                      icon: Icons.search_off,
                      title: 'הרכב לא נמצא במרשם הפעיל',
                      body: 'ייתכן שירד מהכביש, או שהמספר במודעה שגוי.',
                    )
                    : _Record(
                      car: car,
                      data: data,
                      isOwner: isOwner,
                      live: true,
                    ),
        error:
            (err, _) => _Problem(
              title: 'לא הצלחנו להגיע למרשם כרגע',
              body:
                  err is GovApiException
                      ? err.message
                      : 'בדקו את החיבור לאינטרנט ונסו שוב.',
              onRetry: () {
                _searched = null;
                _lookup(plate);
              },
            ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('הרשומה הרשמית'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plate.isNotEmpty) _PlateLine(plate: plate, full: isOwner),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _Record extends StatelessWidget {
  const _Record({
    required this.car,
    required this.data,
    required this.isOwner,
    this.checkedAt,
    this.live = false,
  });

  final CarModel car;
  final GovData data;
  final bool isOwner;
  final DateTime? checkedAt;

  /// Asked just now rather than read from the listing.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final at = checkedAt;
    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        // The seller's refresh card prints the same date; once is enough.
        if (!isOwner || live) ...[
          _AsOf(
            text:
                live
                    ? 'נשלף ממרשם הרכב עכשיו'
                    : at == null
                    ? 'נשמר עם המודעה. תאריך הבדיקה לא נרשם'
                    : 'נבדק במרשם הרכב ב-${DateFormatter.format(at)}',
            sub: live ? null : 'המוכר יכול לרענן את הנתונים.',
          ),
          const SizedBox(height: AppSpace.md),
        ],
        // Only the seller can refresh: it needs the plate, which is theirs.
        if (isOwner && !live) ...[
          // Carries its own bottom margin.
          RegistryRefreshCard(car: car),
        ],
        GovDataCard(data: data),
      ],
    );
  }
}

class _AsOf extends StatelessWidget {
  const _AsOf({required this.text, this.sub});

  final String text;
  final String? sub;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const IconTile(icon: Icons.event_note_outlined, size: 32),
      const SizedBox(width: AppSpace.md),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: AppText.bodySm.copyWith(fontWeight: FontWeight.w700),
            ),
            if (sub != null) Text(sub!, style: context.text.caption),
          ],
        ),
      ),
    ],
  );
}

/// The plate, starred out unless the reader owns the listing.
///
/// Shown rather than omitted because the reader should know the app holds the
/// number and looked the car up with it — that is the whole basis of what is
/// below. Hiding the fact as well as the digits would leave the record looking
/// like it belongs to no particular car.
class _PlateLine extends StatelessWidget {
  const _PlateLine({required this.plate, required this.full});

  final String plate;
  final bool full;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        0,
      ),
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: context.colors.headerTint,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        children: [
          PlateText(
            plate,
            revealable: full,
            style: AppText.h2.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
          Text(
            full
                ? 'המודעה שלכם. קונים רואים כוכביות — הקישו כדי לראות את המספר'
                : 'מספר הרישוי מוסתר. הנתונים למטה נשלפו ממנו',
            textAlign: TextAlign.center,
            style: context.text.caption,
          ),
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'בודקים במרשם הרכב',
    child: ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: const [
        Skeleton(width: 220, height: 20),
        SizedBox(height: AppSpace.lg),
        Skeleton(width: double.infinity, height: 150, radius: AppRadius.xxl),
        SizedBox(height: AppSpace.md),
        Skeleton(width: double.infinity, height: 54, radius: AppRadius.lg),
      ],
    ),
  );
}

/// Something went wrong between us and the answer — said as such, in words
/// rather than whatever the exception printed.
class _Problem extends StatelessWidget {
  const _Problem({
    required this.title,
    required this.body,
    required this.onRetry,
  });

  final String title;
  final String body;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HeroIcon(icon: Icons.cloud_off, size: 60),
            const SizedBox(height: AppSpace.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppText.h3.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              body,
              textAlign: TextAlign.center,
              style: context.text.bodyMuted,
            ),
            const SizedBox(height: AppSpace.md),
            OutlinedButton(
              onPressed: onRetry,
              child: const Text(AppStrings.retry),
            ),
          ],
        ),
      ),
    ),
  );
}
