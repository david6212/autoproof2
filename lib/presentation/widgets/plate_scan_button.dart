import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_palette.dart';
import '../screens/shared/plate_scan_screen.dart';

/// Reads the plate with the camera instead of typing it.
///
/// Sits under every place that asks for a plate. It draws nothing where the
/// reader does not exist: it is an Android component, and in the browser the
/// button would only lead to an apology.
class PlateScanButton extends StatelessWidget {
  const PlateScanButton({super.key, required this.onPlate, this.scan});

  /// The digits that were read. Not called when the person backed out.
  final ValueChanged<String> onPlate;

  /// Replaces the camera screen in tests.
  final Future<String?> Function(BuildContext)? scan;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Widget build(BuildContext context) {
    if (!supported) return const SizedBox.shrink();
    final c = context.colors;
    return OutlinedButton.icon(
      onPressed: () async {
        FocusScope.of(context).unfocus();
        final plate = await (scan ?? scanPlate)(context);
        if (plate != null && context.mounted) onPlate(plate);
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        foregroundColor: c.tealText2,
        // The label's own ink rather than the theme's green outline, which
        // disappears on the green panel this usually sits on.
        side: BorderSide(color: c.tealText2.withValues(alpha: 0.55)),
      ),
      icon: const Icon(Icons.photo_camera_outlined, size: 20),
      label: const Text('סרקו לוחית במצלמה'),
    );
  }
}
