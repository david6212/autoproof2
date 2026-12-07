import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:bonnetcheck/core/utils/listing_photo.dart';

/// Listing photos are shrunk and stripped before upload.
///
/// Added 07/12/2026, before Storage was switched on: full-resolution phone
/// photos were the largest running cost in the cost plan, and a camera's
/// EXIF block carries the GPS position of wherever the car was photographed —
/// usually the seller's home.
void main() {
  Uint8List photo(int w, int h, {bool gps = false, int orientation = 1}) {
    final p = img.Image(width: w, height: h);
    img.fill(p, color: img.ColorRgb8(120, 130, 140));
    if (gps) {
      p.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(32, 1);
      p.exif.gpsIfd['GPSLongitude'] = img.IfdValueRational(34, 1);
    }
    if (orientation != 1) p.exif.imageIfd.orientation = orientation;
    return img.encodeJpg(p, quality: 95);
  }

  test('a large photo comes out no longer than 1600 px on its long edge', () {
    final out = img.decodeJpg(ListingPhoto.prepare(photo(4000, 3000)))!;
    expect(out.width, 1600);
    expect(out.height, 1200);
  });

  test('a portrait photo is limited by its height', () {
    final out = img.decodeJpg(ListingPhoto.prepare(photo(3000, 4000)))!;
    expect(out.height, 1600);
    expect(out.width, 1200);
  });

  test('a small photo is not enlarged', () {
    final out = img.decodeJpg(ListingPhoto.prepare(photo(800, 600)))!;
    expect(out.width, 800);
  });

  test('the GPS position does not survive', () {
    final source = photo(2000, 1500, gps: true);
    expect(img.decodeJpg(source)!.exif.gpsIfd.isEmpty, isFalse,
        reason: 'the fixture must actually carry a position');
    final out = img.decodeJpg(ListingPhoto.prepare(source))!;
    expect(out.exif.gpsIfd.isEmpty, isTrue);
  });

  test('the rotation is applied before the metadata is dropped', () {
    // Orientation 6 = the camera was turned; the stored pixels are sideways.
    final out =
        img.decodeJpg(ListingPhoto.prepare(photo(2000, 1000, orientation: 6)))!;
    expect(out.height, greaterThan(out.width), reason: 'stays upright');
  });

  test('something that is not an image is passed through, not lost', () {
    final junk = Uint8List.fromList([1, 2, 3]);
    expect(ListingPhoto.prepare(junk), same(junk));
  });

  test('the upload and the picker both go through it', () {
    final upload =
        File('lib/data/repositories/storage_repository.dart').readAsStringSync();
    expect(upload, contains('ListingPhoto.prepare('));
    expect(upload, contains('cacheControl'));

    final screen = File('lib/presentation/screens/seller/create_listing_screen.dart')
        .readAsStringSync();
    expect(screen, contains('maxWidth: ListingPhoto.maxDimension'));
  });
}
