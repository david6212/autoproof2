import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Asks where the photo comes from and returns its bytes.
///
/// Null when the person backed out, and also when the photo could not be
/// opened; only the second is said out loud.
Future<Uint8List?> pickPhoto(BuildContext context,
    {required String cameraLabel, int quality = 80}) async {
  final messenger = ScaffoldMessenger.of(context);

  // The web has one file dialog, and a phone's browser already offers the
  // camera inside it.
  var source = ImageSource.gallery;
  if (!kIsWeb) {
    final chosen = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(cameraLabel),
              onTap: () => Navigator.of(c).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('בחרו מהגלריה'),
              onTap: () => Navigator.of(c).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (chosen == null) return null;
    source = chosen;
  }

  try {
    final picked =
        await ImagePicker().pickImage(source: source, imageQuality: quality);
    return await picked?.readAsBytes();
  } catch (_) {
    messenger.showSnackBar(
        const SnackBar(content: Text('לא הצלחנו לפתוח את התמונה')));
    return null;
  }
}
