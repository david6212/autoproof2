import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/utils/phone_alert_plan.dart';

/// The phone's own notification shade.
///
/// Android only. A browser cannot hold a notification for next month, and
/// there is no iOS build.
class PhoneNotifier {
  PhoneNotifier([FlutterLocalNotificationsPlugin? plugin])
      : _given = plugin;

  final FlutterLocalNotificationsPlugin? _given;
  late final _plugin = _given ?? FlutterLocalNotificationsPlugin();

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_car'),
        ),
        onDidReceiveNotificationResponse: (r) => _open(r.payload),
      );

  void Function(String route)? _onOpen;

  void _open(String? route) {
    // Only ever a page this class wrote, checked all the same.
    if (route != null && route.startsWith('/vehicle/')) _onOpen?.call(route);
  }

  /// Calls [onOpen] when a notification is tapped, with the page it is about.
  /// Returns that page when the tap is what started the app.
  Future<String?> listen(void Function(String route) onOpen) async {
    if (!supported) return null;
    await _init();
    final launch = await _plugin.getNotificationAppLaunchDetails();
    // Only now: Android reports the tap that started the app to the callback
    // as well, and the page would open twice.
    _onOpen = onOpen;
    if (launch?.didNotificationLaunchApp != true) return null;
    final route = launch!.notificationResponse?.payload;
    return route != null && route.startsWith('/vehicle/') ? route : null;
  }

  /// Asks Android for permission. False when the answer is no.
  Future<bool> askPermission() async {
    await _init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  Future<bool> allowed() async {
    await _init();
    return await _android?.areNotificationsEnabled() ?? false;
  }

  Future<void> _queue = Future.value();

  /// Replaces everything waiting with [alerts]. One at a time, in order, so
  /// two changes close together cannot interleave.
  Future<void> replaceAll(List<PlannedAlert> alerts) {
    if (!supported) return Future.value();
    return _queue = _queue.then((_) async {
      await _init();
      await _plugin.cancelAll();
      for (final (i, a) in alerts.indexed) {
        await _plugin.zonedSchedule(
          i,
          a.title,
          a.body,
          // An instant, so no time-zone table is needed on the device.
          tz.TZDateTime.from(a.at.toUtc(), tz.UTC),
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'car_reminders',
              'תזכורות לרכב',
              channelDescription: 'טסט, ביטוח, טיפולים ותזכורות שהוספתם',
              category: AndroidNotificationCategory.reminder,
            ),
          ),
          // Within the hour is fine for a date, and asks for no alarm
          // permission.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: a.route,
        );
      }
    }).catchError((Object e) {
      debugPrint('phone notifications: $e');
    });
  }
}
