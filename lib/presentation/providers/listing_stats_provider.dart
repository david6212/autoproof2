import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_config.dart';
import '../../data/models/car_model.dart';
import '../../data/repositories/listing_stats_repository.dart';
import 'analytics_consent_provider.dart';
import 'auth_provider.dart';

final listingStatsRepositoryProvider =
    Provider<ListingStatsRepository>((ref) => ListingStatsRepository());

/// The switch, as a provider so tests can cover both positions of it.
final viewCountingEnabledProvider =
    Provider<bool>((ref) => AppConfig.viewCountingEnabled);

/// Seller only: the rules refuse anybody else.
final listingViewsProvider = StreamProvider.autoDispose.family<int, String>(
    (ref, carId) => ref.watch(listingStatsRepositoryProvider).streamViews(carId));

final listingMessagersProvider =
    StreamProvider.autoDispose.family<int, String>((ref, carId) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(0);
  return ref
      .watch(listingStatsRepositoryProvider)
      .streamMessagers(carId: carId, sellerId: uid);
});

/// The day counting began. A listing older than this had visitors nobody
/// counted, and the screen says so instead of letting its number look whole.
final viewCountingSince = DateTime(2026, 12, 17);

/// Counts the signed-in account as one viewer of a listing.
///
/// Accounts only, David's decision (17/12/2026): a guest has nothing that
/// tells one visit from a thousand, so counting guests let anybody inflate the
/// number. The once-per-account rule itself is kept by `firestore.rules`.
///
/// And only with the reader's consent to measurement. The profile says
/// "כבויה. לא נשלחת שום מדידה", and this is a measurement.
class ListingViewRecorder {
  ListingViewRecorder(this._ref);

  final Ref _ref;

  /// Handled in this run, so a rebuild does not ask the database again.
  final _done = <String>{};

  Future<void> record(CarModel car) async {
    if (!_ref.read(viewCountingEnabledProvider)) return;
    if (!_ref.read(analyticsAllowedProvider)) return;
    if (car.isDemo || car.status != CarStatus.active) return;
    String? key;
    try {
      // Waited for, not peeked at: on a cold link the session is still being
      // restored.
      final uid = (await _ref.read(authStateProvider.future))?.uid;
      if (uid == null || uid == car.sellerId) return;
      if (!_ref.read(analyticsAllowedProvider)) return;
      key = '${car.id}/$uid';
      if (!_done.add(key)) return;
      await _ref
          .read(listingStatsRepositoryProvider)
          .addView(carId: car.id, uid: uid);
    } catch (_) {
      // A counter must never get between a buyer and a listing.
      _done.remove(key);
    }
  }
}

final listingViewRecorderProvider =
    Provider<ListingViewRecorder>((ref) => ListingViewRecorder(ref));
