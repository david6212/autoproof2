import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/phone_alert_plan.dart';
import '../../data/sources/local/phone_notifier.dart';
import 'alert_prefs_provider.dart';
import 'auth_provider.dart';
import 'vehicle_provider.dart';

final phoneNotifierProvider = Provider<PhoneNotifier>((ref) => PhoneNotifier());

/// Whether the owner asked for notifications on the phone itself.
///
/// **Off until they switch it on.** Android asks for permission once and
/// remembers a no, so the question belongs to the moment somebody wants it.
class PhoneAlertsNotifier extends Notifier<bool> {
  static const key = 'alerts.phone';

  @override
  bool build() {
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key) ?? false) state = true;
    } catch (_) {}
  }

  /// False when Android refused: the switch then stays off.
  Future<bool> set(bool on) async {
    if (on && !await ref.read(phoneNotifierProvider).askPermission()) {
      return false;
    }
    state = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, on);
    if (!on) await ref.read(phoneNotifierProvider).replaceAll(const []);
    return true;
  }
}

final phoneAlertsProvider =
    NotifierProvider<PhoneAlertsNotifier, bool>(PhoneAlertsNotifier.new);

/// Keeps what the phone has waiting in step with the garage. Watched for its
/// effect, from the root of the app.
final phoneAlertSyncProvider = Provider<void>((ref) {
  final phone = ref.watch(phoneNotifierProvider);
  if (!phone.supported || !ref.watch(phoneAlertsProvider)) return;

  final auth = ref.watch(authStateProvider);
  // Still starting. Clearing now would drop every reminder on each launch.
  if (!auth.hasValue) return;
  // Signed out, or the reminders switched off: the phone must not go on
  // showing somebody's car to whoever holds it next.
  if (auth.value == null ||
      !ref.watch(alertEnabledProvider(AlertKind.reminders))) {
    phone.replaceAll(const []);
    return;
  }

  final vehicles = ref.watch(myVehiclesProvider);
  if (!vehicles.hasValue) return;
  final list = vehicles.requireValue;
  // A list still loading would read as "nothing is due".
  for (final v in list) {
    if (!ref.watch(vehicleRemindersProvider(v.id)).hasValue) return;
    if (v.hasServicePlan &&
        !ref.watch(vehicleServicesProvider(v.id)).hasValue) {
      return;
    }
  }
  phone.replaceAll(PhoneAlertPlan.build(
    vehicles: list,
    duesOf: (v) => ref.watch(carDuesProvider(v.id)),
    now: DateTime.now(),
  ));
});
