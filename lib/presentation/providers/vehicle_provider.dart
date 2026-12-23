import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/car_due.dart';
import '../../core/utils/validators.dart';

import '../../core/utils/document_redactor.dart';
import '../../data/models/car_model.dart' show CarModel, CarStatus;
import '../../data/models/expense.dart';
import '../../data/models/gov_data_model.dart';
import '../../data/models/ownership_transfer.dart';
import '../../data/models/past_vehicle.dart';
import '../../data/models/service_record.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/vehicle_document.dart';
import '../../data/models/vehicle_reminder.dart';
import '../../data/repositories/document_repository.dart';
import '../../data/repositories/expense_repository.dart';
import '../../data/repositories/service_repository.dart';
import '../../data/repositories/transfer_repository.dart';
import '../../data/repositories/vehicle_repository.dart';
import '../../data/sources/remote/gov_api_service.dart' show GovApiException;
import 'auth_provider.dart';
import 'cars_provider.dart' show carRepositoryProvider;
import 'gov_api_provider.dart';

final vehicleRepositoryProvider =
    Provider<VehicleRepository>((ref) => VehicleRepository());

final serviceRepositoryProvider =
    Provider<ServiceRepository>((ref) => ServiceRepository());

final expenseRepositoryProvider =
    Provider<ExpenseRepository>((ref) => ExpenseRepository());

final documentRepositoryProvider =
    Provider<DocumentRepository>((ref) => DocumentRepository());

/// The signed-in owner's garage. Empty for a guest — the passport is private
/// by definition, so there is nothing to show without an account.
final myVehiclesProvider = StreamProvider<List<Vehicle>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(vehicleRepositoryProvider).watchMyVehicles(uid);
});

final vehicleProvider = StreamProvider.family<Vehicle?, String>(
  (ref, id) => ref.watch(vehicleRepositoryProvider).watchVehicle(id),
);

final vehicleServicesProvider =
    StreamProvider.family<List<ServiceRecord>, String>(
  (ref, id) => ref.watch(serviceRepositoryProvider).watchServices(id),
);

final vehicleRemindersProvider =
    StreamProvider.family<List<VehicleReminder>, String>(
  (ref, id) => ref.watch(vehicleRepositoryProvider).watchReminders(id),
);

/// What is coming up on one car, most pressing first. See [CarDue].
///
/// The service records are read only for a car whose owner gave an interval:
/// without one they cannot change the answer.
final carDuesProvider = Provider.family<List<CarDue>, String>((ref, id) {
  final v = (ref.watch(myVehiclesProvider).valueOrNull ?? const <Vehicle>[])
      .where((v) => v.id == id)
      .firstOrNull;
  if (v == null) return const [];
  return CarDue.all(
    vehicle: v,
    reminders: ref.watch(vehicleRemindersProvider(v.id)).valueOrNull ?? const [],
    services: v.hasServicePlan
        ? ref.watch(vehicleServicesProvider(v.id)).valueOrNull ?? const []
        : const [],
  );
});

final vehicleExpensesProvider = StreamProvider.family<List<Expense>, String>(
  (ref, id) => ref.watch(expenseRepositoryProvider).watchExpenses(id),
);

final vehicleDocumentsProvider =
    StreamProvider.family<List<VehicleDocument>, String>(
  (ref, id) => ref.watch(documentRepositoryProvider).watchDocuments(id),
);

/// The buyer's view of a listed car's documents — only what the owner shared.
///
/// A one-shot read rather than a stream: a visitor reading a listing does not
/// need live updates, and the query is constrained to shared documents because
/// the rules would refuse anything broader.
final sharedDocumentsProvider =
    FutureProvider.family<List<VehicleDocument>, String>((ref, id) async {
  try {
    return await ref.watch(documentRepositoryProvider).sharedDocuments(id);
  } catch (_) {
    // A car that has been de-listed closes its documents again. That is the
    // rule working, not an error worth showing anyone.
    return const [];
  }
});

/// Checks the government recall dataset for every car in the garage that has
/// not been checked today, and stores what it found.
///
/// This is the Spark-plan substitute for the spec's nightly Cloud Function.
/// There is no server to notice a new recall while the app is shut, so the
/// check happens when the owner opens their garage. That is later than a push
/// notification would be, and it is honest — the app never implies it is
/// watching in the background.
///
/// Failures are swallowed on purpose. A recall check that cannot reach the API
/// must not take down the garage, and the last known count stays on screen.
final recallWatchProvider = FutureProvider<void>((ref) async {
  final vehicles = ref.watch(myVehiclesProvider).valueOrNull ?? const [];
  final repo = ref.read(vehicleRepositoryProvider);
  final gov = ref.read(govApiRepositoryProvider);

  for (final v in vehicles) {
    if (!v.needsRecallCheck) continue;
    try {
      final data = await gov.lookupPlate(v.plate);
      await repo.markRecallChecked(v.id, data.recalls.length);
    } catch (_) {
      // Leave both fields alone, so the next open tries again rather than
      // recording a zero that was never measured.
    }
  }
});

/// What the add-vehicle screen is doing right now.
enum AddVehicleStep { enterPlate, confirm, saving, done }

class AddVehicleState {
  final AddVehicleStep step;
  final GovData? found;
  final String? error;
  final String? createdVehicleId;

  /// Set when the plate is already in this owner's garage — adding it twice
  /// would split one car's history across two passports.
  final Vehicle? alreadyOwned;

  const AddVehicleState({
    this.step = AddVehicleStep.enterPlate,
    this.found,
    this.error,
    this.createdVehicleId,
    this.alreadyOwned,
  });

  AddVehicleState copyWith({
    AddVehicleStep? step,
    GovData? found,
    String? error,
    String? createdVehicleId,
    Vehicle? alreadyOwned,
    bool clearError = false,
  }) =>
      AddVehicleState(
        step: step ?? this.step,
        found: found ?? this.found,
        error: clearError ? null : (error ?? this.error),
        createdVehicleId: createdVehicleId ?? this.createdVehicleId,
        alreadyOwned: alreadyOwned ?? this.alreadyOwned,
      );
}

/// Plate → official lookup → confirm → passport.
///
/// The lookup goes through the existing government engine. There is no second
/// API client here on purpose: the six datasets, the verified resource ids and
/// the Hebrew error messages already exist and are already tested.
class AddVehicleController extends AutoDisposeNotifier<AddVehicleState> {
  @override
  AddVehicleState build() => const AddVehicleState();

  Future<void> lookup(String rawPlate) async {
    final plate = VehicleRepository.normalisePlate(rawPlate);
    final invalid = Validators.plate(plate);
    if (invalid != null) {
      state = state.copyWith(error: invalid);
      return;
    }

    state = const AddVehicleState(step: AddVehicleStep.enterPlate);

    try {
      // Inside the try: it is a network read too, and a failure here used to
      // escape the method and leave the screen waiting for an answer.
      final uid = ref.read(authStateProvider).valueOrNull?.uid;
      if (uid != null) {
        final existing =
            await ref.read(vehicleRepositoryProvider).findMyVehicleByPlate(
                  uid,
                  plate,
                );
        if (existing != null) {
          state = state.copyWith(
            alreadyOwned: existing,
            error: 'הרכב הזה כבר נמצא ברשימה שלכם',
          );
          return;
        }
      }

      final data = await ref.read(govApiRepositoryProvider).lookupPlate(plate);
      state = AddVehicleState(step: AddVehicleStep.confirm, found: data);
    } on GovApiException catch (e) {
      state = state.copyWith(error: e.message);
    } catch (_) {
      state = state.copyWith(error: 'לא הצלחנו לשלוף את נתוני הרכב');
    }
  }

  void back() => state = const AddVehicleState();

  /// Creates the passport, and the one reminder we can honestly derive.
  Future<String?> save({
    required String nickname,
    required int currentKm,
    DateTime? purchaseDate,
    int? purchasePrice,
  }) async {
    final car = state.found;
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (car == null || uid == null) return null;

    state = state.copyWith(step: AddVehicleStep.saving, clearError: true);
    try {
      final repo = ref.read(vehicleRepositoryProvider);
      final id = await repo.createVehicle(
        ownerId: uid,
        plate: car.plate,
        nickname: nickname,
        currentKm: currentKm,
        purchaseDate: purchaseDate,
        purchasePrice: purchasePrice,
        govSnapshot: {
          'make': car.make,
          'model': car.commercialName.isNotEmpty ? car.commercialName : car.model,
          'year': car.year,
          'color': car.color,
          'fuelType': car.fuelType,
          'trim': car.trim,
          'lastTestKm': car.lastTestKm,
          'licenseExpiry': car.licenseExpiry,
          'tozeretCd': car.tozeretCd,
          'degemCd': car.degemCd,
        },
      );

      // The test expiry is the only date we can derive from official data, so
      // it is the only reminder created automatically. Everything else is the
      // owner's to enter — inventing a service interval would be us making a
      // claim about their car.
      //
      // Best-effort. The car is saved by now; reporting a failed reminder as
      // "not saved" sent the owner back to press the button again, and the
      // second press made a second copy of the car.
      final expiry = car.licenseExpiry;
      if (expiry != null) {
        try {
          await repo.addReminder(
            id,
            VehicleReminder(
              id: '',
              type: ReminderType.test,
              title: 'טסט שנתי',
              dueDate: expiry,
              source: ReminderSource.auto,
              createdAt: DateTime.now(),
            ),
          );
        } catch (_) {}
      }

      state = state.copyWith(step: AddVehicleStep.done, createdVehicleId: id);
      return id;
    } catch (_) {
      state = state.copyWith(
        step: AddVehicleStep.confirm,
        error: 'לא הצלחנו לשמור את הרכב. נסו שוב',
      );
      return null;
    }
  }
}

final addVehicleControllerProvider =
    AutoDisposeNotifierProvider<AddVehicleController, AddVehicleState>(
  AddVehicleController.new,
);

/// Writes one service record, with its receipt if there is one.
///
/// The whole flow is a single method because a half-written record is worse
/// than none: the receipt is uploaded against an id reserved in advance, and
/// only then is the record committed together with the vehicle's counters.
class AddServiceController extends AutoDisposeAsyncNotifier<void> {
  @override
  Future<void> build() async {}

  /// True when the last [submit] saved the record but not its receipt. The
  /// record is not rolled back for it — the owner keeps what they typed — but
  /// the screen says so instead of letting them believe it is attached.
  bool receiptFailed = false;

  Future<bool> submit({
    required String vehicleId,
    required ServiceType type,
    required String title,
    required DateTime date,
    required int km,
    required int cost,
    String? garageName,
    /// The directory entry the owner picked, when they picked one.
    String? placeId,
    String? notes,
    Uint8List? receiptBytes,
    String receiptContentType = 'image/jpeg',
    String? correctsServiceId,
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) return false;

    state = const AsyncLoading();
    receiptFailed = false;
    final result = await AsyncValue.guard(() async {
      final services = ref.read(serviceRepositoryProvider);
      final id = services.newServiceId(vehicleId);

      await services.addService(
        vehicleId,
        ServiceRecord(
          id: id,
          type: type,
          title: title.trim(),
          date: date,
          km: km,
          cost: cost,
          garageName: (garageName ?? '').trim().isEmpty ? null : garageName!.trim(),
          placeId: placeId,
          notes: (notes ?? '').trim().isEmpty ? null : notes!.trim(),
          addedByOwnerId: uid,
          createdAt: DateTime.now(),
          correctsServiceId: correctsServiceId,
        ),
      );

      // After the record, deliberately. A receipt that fails to save must not
      // cost the owner the entry they just typed out — they can add it later
      // as a correction, which is what the old best-effort upload protected
      // too.
      if (receiptBytes != null) {
        try {
          await services.setReceipt(
            vehicleId: vehicleId,
            serviceId: id,
            bytes: receiptBytes,
          );
        } catch (_) {
          // Left without a receipt; the record stands, and the screen says so.
          receiptFailed = true;
        }
      }
    });

    state = result;
    return !result.hasError;
  }

  /// Saves changes to a record the owner already entered.
  ///
  /// Takes the original so the fields an edit may not touch — who wrote it,
  /// when it entered the history, the receipt — travel through untouched. The
  /// security rule refuses an update that changes the first two, so building
  /// the new record from the old one is not just tidy: it is what makes the
  /// write legal.
  Future<bool> saveEdit({
    required String vehicleId,
    required ServiceRecord original,
    required ServiceType type,
    required String title,
    required DateTime date,
    required int km,
    required int cost,
    String? garageName,
    String? placeId,
    String? notes,

    /// A receipt picked while editing. The form offered one and this method
    /// had nowhere to put it, so it vanished under a "saved".
    Uint8List? receiptBytes,
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) return false;

    state = const AsyncLoading();
    receiptFailed = false;
    final result = await AsyncValue.guard(() async {
      await ref.read(serviceRepositoryProvider).updateService(
            vehicleId,
            original.edited(
              type: type,
              title: title.trim(),
              date: date,
              km: km,
              cost: cost,
              garageName:
                  (garageName ?? '').trim().isEmpty ? null : garageName!.trim(),
              placeId: placeId,
              notes: (notes ?? '').trim().isEmpty ? null : notes!.trim(),
              at: DateTime.now(),
            ),
          );

      if (receiptBytes != null) {
        try {
          final services = ref.read(serviceRepositoryProvider);
          await services.setReceipt(
            vehicleId: vehicleId,
            serviceId: original.id,
            bytes: receiptBytes,
          );
          // Buyers were shown a copy of the old image. The owner chooses
          // again what to hide on the new one.
          if (original.receiptShared) {
            await services.unshareReceipt(
                vehicleId: vehicleId, serviceId: original.id);
          }
        } catch (_) {
          receiptFailed = true;
        }
      }
    });

    state = result;
    return !result.hasError;
  }
}

final addServiceControllerProvider =
    AutoDisposeAsyncNotifierProvider<AddServiceController, void>(
  AddServiceController.new,
);

/// Add, fix and remove running costs.
///
/// Everything the service controller refuses to do, this one does — because
/// the two ledgers are answering different questions. This one is the owner's
/// budget and nobody else ever reads it.
class ExpenseActions {
  ExpenseActions(this._ref);

  final Ref _ref;

  Future<void> add(String vehicleId, Expense expense) =>
      _ref.read(expenseRepositoryProvider).addExpense(vehicleId, expense);

  Future<void> update(String vehicleId, Expense expense) =>
      _ref.read(expenseRepositoryProvider).updateExpense(vehicleId, expense);

  Future<void> remove(String vehicleId, String expenseId) =>
      _ref.read(expenseRepositoryProvider).deleteExpense(vehicleId, expenseId);
}

final expenseActionsProvider = Provider<ExpenseActions>(ExpenseActions.new);

/// Upload a document, share it, unshare it, delete it.
class DocumentActions {
  DocumentActions(this._ref);

  final Ref _ref;

  /// Saves a document that has ALREADY been through [DocumentRedactor].
  ///
  /// Taking a [RedactedDocument] rather than raw bytes is the enforcement:
  /// there is no way to reach the repository with a file that skipped the
  /// redactor, so no upload path can accidentally store an original with its
  /// EXIF block and its ID number intact.
  Future<String?> save({
    required String vehicleId,
    required RedactedDocument redacted,
    required DocumentType type,
    required String title,
    bool shareWithBuyers = false,
  }) async {
    final uid = _ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) return null;
    return _ref.read(documentRepositoryProvider).saveDocument(
          uid: uid,
          vehicleId: vehicleId,
          redacted: redacted,
          type: type,
          title: title,
          shareWithBuyers: shareWithBuyers,
        );
  }

  /// The image itself, fetched only when someone opens it.
  Future<Uint8List?> bytes(String vehicleId, String documentId) =>
      _ref.read(documentRepositoryProvider).fileBytes(vehicleId, documentId);

  Future<void> setShared(String vehicleId, String documentId, bool shared) =>
      _ref
          .read(documentRepositoryProvider)
          .setShared(vehicleId, documentId, shared);

  Future<void> rename(String vehicleId, String documentId, String title) =>
      _ref.read(documentRepositoryProvider).rename(vehicleId, documentId, title);

  Future<void> remove(String vehicleId, VehicleDocument document) =>
      _ref.read(documentRepositoryProvider).deleteDocument(vehicleId, document);
}

final documentActionsProvider = Provider<DocumentActions>(DocumentActions.new);

/// Gives an already-published listing somewhere to record its service history.
///
/// The passport was built for people who add a car and live with it for years.
/// This is the other kind of seller: they published the ordinary way, and only
/// then realised they can show what they have done to the car. Rather than a
/// second, weaker mechanism for them — a free-text "what I did" box, which is
/// what the description field already is and carries no weight — they get the
/// real one, retroactively.
///
/// Returns the passport id, or null when the listing is not theirs to document.
final documentListingProvider =
    Provider<Future<String?> Function(CarModel car)>((ref) {
  return (car) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null || car.sellerId != uid) return null;

    final repo = ref.read(vehicleRepositoryProvider);

    // One passport per car per owner. Somebody who publishes, removes the
    // listing and publishes again must land back on the same history rather
    // than starting a second one.
    final linked = await repo.findMyVehicleByListing(uid, car.id);
    if (linked != null) return linked.id;

    // The public listing has not carried the plate since 08/2026. Reading it
    // from there made a passport with no number, and never found the one the
    // owner already had.
    final plate = car.plate.isNotEmpty
        ? car.plate
        : await ref.read(carRepositoryProvider).plateFor(car.id);
    if (plate.isEmpty) return null;

    final existing = await repo.findMyVehicleByPlate(uid, plate);
    final vehicleId = existing?.id ??
        await repo.createVehicle(
          ownerId: uid,
          plate: plate,
          currentKm: car.km,
          govSnapshot: {
            'make': car.make,
            'model': car.model,
            'year': car.year,
            'color': car.color,
            'fuelType': car.fuel,
          },
        );

    await repo.attachToListing(vehicleId, car.id);
    return vehicleId;
  };
});

final transferRepositoryProvider =
    Provider<TransferRepository>((ref) => TransferRepository());

/// Minting a handover code, and spending one.
class TransferActions {
  TransferActions(this._ref);

  final Ref _ref;

  Future<String> createFor(Vehicle vehicle, {String vehicleTitle = ''}) {
    return _ref.read(transferRepositoryProvider).createTransfer(
          vehicle: vehicle,
          carId: vehicle.activeCarId,
          vehicleTitle: vehicleTitle,
        );
  }

  /// Closes a listing without handing the passport to anyone — the car was
  /// sold outside the app, or the seller changed their mind.
  Future<void> closeWithoutTransfer(Vehicle vehicle, CarStatus status) {
    return _ref.read(carRepositoryProvider).closeListing(
          carId: vehicle.activeCarId!,
          status: status,
          vehicleId: vehicle.id,
        );
  }

  Future<OwnershipTransfer?> lookup(String code) =>
      _ref.read(transferRepositoryProvider).findByCode(code);

  Future<void> claim(OwnershipTransfer transfer) async {
    final uid = _ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) throw StateError('צריך להתחבר כדי לתבוע רכב');
    await _ref
        .read(transferRepositoryProvider)
        .claim(transfer: transfer, buyerUid: uid);
  }
}

final transferActionsProvider = Provider<TransferActions>(TransferActions.new);

/// Whether a handover code has been spent, read from the transfer itself.
/// Null when there is no such transfer.
final handoverStatusProvider =
    FutureProvider.autoDispose.family<OwnershipTransfer?, String>(
  (ref, code) => ref.watch(transferRepositoryProvider).findByCode(code),
);

/// Cars this user has handed on. Empty for a guest.
final pastVehiclesProvider = StreamProvider<List<PastVehicle>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(transferRepositoryProvider).watchPastVehicles(uid);
});
