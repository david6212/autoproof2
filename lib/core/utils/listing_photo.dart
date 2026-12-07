import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Readies a listing photo for upload: no larger than it needs to be, and
/// carrying nothing but the picture.
///
/// **Size.** A phone photo is 3–5 MB at full resolution, and every buyer who
/// opens the listing downloads it. Storage traffic is billed per gigabyte, so
/// unshrunk photos were the largest running cost in the 07/12/2026 cost plan.
/// 1600 px on the long edge is sharper than any phone screen shows a listing
/// photo, and lands around 200–400 KB.
///
/// **Metadata.** A camera writes the GPS position into the file. A seller
/// photographing the car on their own driveway would otherwise publish their
/// home address to anyone who downloads the picture. Re-encoding keeps the
/// pixels and drops the EXIF block — after the rotation it carries has been
/// applied, so an upright photo stays upright.
///
/// The picker is asked to shrink first (`maxWidth`/`maxHeight`), which is fast
/// and native; this is the guarantee, because a picker on some platforms
/// returns the original untouched.
class ListingPhoto {
  ListingPhoto._();

  static const maxDimension = 1600;
  static const quality = 80;

  /// The bytes to upload, or the original when it cannot be decoded — a
  /// format this cannot read is still better uploaded than lost, and the
  /// picker has already had its chance to shrink it.
  static Uint8List prepare(Uint8List source) {
    // `decodeImage` throws on some short or unknown inputs instead of
    // returning null; both mean the same thing here.
    img.Image? decoded;
    try {
      decoded = img.decodeImage(source);
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) return source;

    var picture = img.bakeOrientation(decoded);
    final longest =
        picture.width > picture.height ? picture.width : picture.height;
    if (longest > maxDimension) {
      picture = picture.width >= picture.height
          ? img.copyResize(picture, width: maxDimension)
          : img.copyResize(picture, height: maxDimension);
    }
    picture.exif = img.ExifData();
    return img.encodeJpg(picture, quality: quality);
  }
}
