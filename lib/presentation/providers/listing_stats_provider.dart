import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/car_model.dart';
import '../../data/repositories/listing_stats_repository.dart';
import 'analytics_consent_provider.dart';
import 'auth_provider.dart';

final listingStatsRepositoryProvider =
    Provider<ListingStatsRepository>((ref) => ListingStatsRepository());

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

/// Counts this device as one viewer of a listing, at most once.
///
/// Only with the reader's consent to measurement. The profile says "כבויה. לא
/// נשלחת שום מדידה" and the cookie policy says the same, and a view count is a
/// measurement even when it names nobody.
class ListingViewRecorder {
  ListingViewRecorder(this._ref);

  final Ref _ref;

  /// Started in this run, so two rebuilds cannot both pass the stored check.
  final _started = <String>{};

  /// Enough to remember, without a list that grows for ever on the device.
  static const _keep = 500;

  Future<void> record(CarModel car) async {
    if (!_ref.read(analyticsAllowedProvider)) return;
    if (car.isDemo || car.status != CarStatus.active) return;
    if (!_started.add(car.id)) return;
    try {
      // Waited for, not peeked at: on a cold link the session is still being
      // restored, and a peek would count sellers looking at their own car.
      final user = await _ref.read(authStateProvider.future);
      if (user?.uid == car.sellerId) return;

      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getStringList(viewedListingsKey) ?? const <String>[];
      if (seen.contains(car.id)) return;

      await _ref.read(listingStatsRepositoryProvider).addView(car.id);

      // Withdrawn while the write was in flight: the list was just erased.
      if (!_ref.read(analyticsAllowedProvider)) return;
      final next = [
        ...?prefs.getStringList(viewedListingsKey),
        car.id,
      ];
      await prefs.setStringList(viewedListingsKey,
          next.length > _keep ? next.sublist(next.length - _keep) : next);
    } catch (_) {
      // A counter must never get between a buyer and a listing.
      _started.remove(car.id);
    }
  }
}

final listingViewRecorderProvider =
    Provider<ListingViewRecorder>((ref) => ListingViewRecorder(ref));
