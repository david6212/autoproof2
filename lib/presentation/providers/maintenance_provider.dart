import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/maintenance/maintenance_schedule.dart';

/// The bundled maker tables. An unreadable file is an empty catalogue, not
/// an error: the owner's own interval from the car's book works without it.
final maintenanceCatalogProvider =
    FutureProvider<MaintenanceCatalog>((ref) async {
  try {
    final raw =
        await rootBundle.loadString('assets/data/maintenance_schedules.json');
    return MaintenanceCatalog.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  } catch (_) {
    return MaintenanceCatalog.empty;
  }
});
