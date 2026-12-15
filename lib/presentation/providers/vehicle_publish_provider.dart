import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/car_model.dart';
import '../../data/models/gov_data_model.dart';
import '../../data/models/vehicle.dart';
import '../../data/sources/remote/gov_api_service.dart';
import 'auth_provider.dart';
import 'cars_provider.dart';
import 'gov_api_provider.dart';

/// Why a listing from the garage was not published, in words for the seller.
class PublishRefused implements Exception {
  const PublishRefused(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Publishing a car straight out of its passport.
///
/// **It has to produce the same listing the ordinary flow does.** It used to
/// write a thinner one: no registry answer, so a buyer — who never gets the
/// plate — saw no official section at all; no earlier listings of the plate,
/// so the odometer-rollback check had nothing to compare; the ownership type
/// blank; "יד 1" for every car; and the one-listing-per-seller rule skipped.
/// The two paths now differ only in what the seller has to type.
class VehiclePublisher {
  VehiclePublisher(this._ref);

  final Ref _ref;

  /// Asks the registry about the car now, as the ordinary flow does.
  ///
  /// Fresh rather than the passport's copy: the listing carries the date it
  /// was checked, and a buyer reads that date as "this is what the registry
  /// said then".
  Future<GovData> registry(Vehicle vehicle) async {
    final GovData gov;
    try {
      gov = await _ref.read(govApiRepositoryProvider).lookupPlate(vehicle.plate);
    } on GovApiException catch (e) {
      throw PublishRefused(e.kind == GovApiErrorKind.notFound
          ? 'הרכב לא נמצא במרשם הרכב, ולכן אי אפשר לפרסם אותו.'
          : 'לא קיבלנו תשובה ממרשם הרכב, ולכן המודעה עוד לא פורסמה. '
              'נסו שוב בעוד כמה דקות.');
    } catch (_) {
      throw const PublishRefused('לא קיבלנו תשובה ממרשם הרכב, ולכן המודעה '
          'עוד לא פורסמה. נסו שוב בעוד כמה דקות.');
    }
    // A listing from the garage is labelled "בעלים פרטי", and the ordinary
    // flow refuses that label for a car the registry does not hold as
    // private. Same rule here — the ordinary flow is where an agent or a
    // dealer says so.
    if (gov.ownershipType.isNotEmpty && !gov.isPrivate) {
      throw PublishRefused('הרכב רשום כ"${gov.ownershipType}" ולא כרכב פרטי. '
          'אם אתם מוכרים אותו כסוכן או כסוחר, פרסמו דרך "פרסום מודעה".');
    }
    return gov;
  }

  /// Writes the listing. Returns its id.
  Future<String> publish({
    required Vehicle vehicle,
    required GovData gov,
    required double price,
    required int km,
    required int hand,
    required String area,
    String reason = '',
    String description = '',
  }) async {
    final uid = _ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) throw const PublishRefused('צריך להתחבר כדי לפרסם.');

    final repo = _ref.read(carRepositoryProvider);
    if (await repo.hasActiveListing(uid)) {
      throw const PublishRefused(
          'כבר יש לכם מודעה פעילה. ניתן לפרסם רכב אחד בכל פעם.');
    }

    final car = CarModel(
      id: '',
      plate: vehicle.plate,
      make: gov.make,
      model: gov.commercialName.isNotEmpty ? gov.commercialName : gov.model,
      year: gov.year,
      price: price,
      km: km,
      hand: hand,
      handStated: true,
      area: area,
      sellerId: uid,
      status: CarStatus.active,
      govData: {
        'fuelType': gov.fuelType,
        'color': gov.color,
        'ownershipType': gov.ownershipType,
      },
      govSnapshot: gov.toSnapshot(),
      govCheckedAt: DateTime.now(),
      plateHistorySnapshot: [
        for (final snap in await repo.getPlateHistory(vehicle.plate))
          snap.toMap(),
      ],
      fuel: gov.fuelType,
      color: gov.color,
      ownership: gov.ownershipType,
      spec: gov.spec,
      photos: const [],
      reasonForSelling: reason.trim(),
      description: description.trim(),
      createdAt: DateTime.now(),
      vehicleId: vehicle.id,
      hasDocumentedHistory: vehicle.hasDocumentedHistory,
      serviceCount: vehicle.serviceCount,
      historySpanMonths: vehicle.historySpanMonths,
    );

    final String carId;
    try {
      carId = await repo.publishFromVehicle(car: car, vehicleId: vehicle.id);
    } catch (_) {
      throw const PublishRefused('לא הצלחנו לפרסם. נסו שוב');
    }

    // Same cross-listing memory the ordinary publish writes. Best-effort: it
    // must never cost the seller their listing.
    try {
      await repo.recordPlateSnapshot(
        plate: car.plate,
        carId: carId,
        km: car.km,
        price: car.price,
        sellerType: car.sellerType,
        area: car.area,
      );
    } catch (_) {}

    return carId;
  }
}

final vehiclePublisherProvider =
    Provider<VehiclePublisher>(VehiclePublisher.new);
