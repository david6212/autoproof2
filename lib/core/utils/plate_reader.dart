import 'dart:typed_data';

import 'plate_formatter.dart';

/// A plate on its way to the plate check, and how it got there.
class PlateToCheck {
  const PlateToCheck(this.digits, {this.scanned = false});

  final String digits;
  final bool scanned;
}

/// One line of text found in a picture, and where its middle is.
class ReadLine {
  const ReadLine(this.text, {required this.height, this.offCentre = 0});

  final String text;

  /// How tall the line is in the picture, in any unit, as long as every line
  /// from the same picture uses the same one.
  final double height;

  /// Distance of the line's middle from the picture's, in the same unit.
  final double offCentre;
}

/// Finds an Israeli number plate among the lines a text recogniser read.
///
/// **Reading a plate wrong is worse than not reading it.** One wrong digit is
/// a different car, with a real answer behind it, and nothing on the result
/// says so. So this only accepts what is shaped like a plate, never guesses a
/// letter into a digit, and [PlateVote] asks for the same answer several times.
class PlateReader {
  PlateReader._();

  /// What a recogniser makes of the dash printed on the plate: a dash, a dot,
  /// a bullet, a space, or nothing. Never a comma or a slash, which is how
  /// prices and dates are written.
  static const _gap = r'[ \-\u2010-\u2015\u00B7\u2022\u2219.:]{0,3}';

  static final _plate = RegExp(
    '(?<![0-9])(?:'
    '([0-9]{3})$_gap([0-9]{2})$_gap([0-9]{3})'
    '|([0-9]{2})$_gap([0-9]{3})$_gap([0-9]{2})'
    ')(?![0-9])',
  );

  /// A longer number holding a plate-shaped piece: a phone number, a chassis
  /// number, a barcode.
  static final _longNumber = RegExp('[0-9](?:$_gap[0-9]){8,}');

  /// The plate in one line of text, digits only, or null.
  static String? inText(String text) {
    // Latin letters touching the digits mean a chassis number or a model code.
    // The "IL" of the blue band is the exception: it is printed on the plate.
    final line = text.replaceFirst(RegExp(r'^\s*IL\s*', caseSensitive: false), '');
    if (_longNumber.hasMatch(line)) return null;
    final m = _plate.firstMatch(line);
    if (m == null) return null;
    final before = m.start == 0 ? '' : line[m.start - 1];
    final after = m.end == line.length ? '' : line[m.end];
    // \u20AA is the shekel sign: a price is not a plate.
    final joined = RegExp(r'[A-Za-z,/\u20AA$]');
    if (joined.hasMatch(before) || joined.hasMatch(after)) return null;
    return PlateFormatter.digitsOnly(m[0]!);
  }

  /// The plate being pointed at: of all the plates in the picture, the one
  /// nearest its middle, counted in the plate's own size so a big plate
  /// slightly to the side beats a tiny one behind it.
  static String? best(Iterable<ReadLine> lines) {
    String? found;
    var foundAt = double.infinity;
    for (final line in lines) {
      final plate = inText(line.text);
      if (plate == null || line.height <= 0) continue;
      final at = line.offCentre / line.height;
      if (at < foundAt) {
        found = plate;
        foundAt = at;
      }
    }
    return found;
  }
}

/// Agrees on a plate over several frames.
///
/// A moving phone misreads a digit now and then, but not the same digit the
/// same way each time. The answer is accepted only once one number has been
/// read [needed] times in the last [window] readings and no other number has
/// been read more than once in them.
class PlateVote {
  PlateVote({this.needed = 3, this.window = 6});

  final int needed;
  final int window;
  final _last = <String>[];

  /// Adds what one frame said. Returns the agreed plate, or null.
  String? add(String? plate) {
    if (plate == null) return null;
    _last.add(plate);
    if (_last.length > window) _last.removeAt(0);
    final mine = _last.where((p) => p == plate).length;
    if (mine < needed) return null;
    final others = _last.where((p) => p != plate).toList();
    final contested =
        others.any((p) => others.where((q) => q == p).length > 1);
    return contested ? null : plate;
  }

  void clear() => _last.clear();
}

/// The strip of a camera frame that sits behind the frame drawn on screen, as
/// NV21, the format the recogniser takes.
///
/// Only the strip is read. It is faster, and the car parked beside the one
/// being scanned is never looked at.
class PlateStrip {
  const PlateStrip(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;

  /// Cuts the strip out of the brightness plane of a camera frame.
  ///
  /// [share] is how much of the picture's height, as the person sees it, is
  /// kept around the middle. [quarterTurn] is true when the sensor lies on its
  /// side relative to the screen, as it does on a phone held upright: the
  /// picture's height is then the frame's width.
  ///
  /// The colour half is filled with grey. A plate is dark ink on yellow and
  /// the recogniser reads brightness.
  static PlateStrip? fromLuma(
    Uint8List luma, {
    required int width,
    required int height,
    required int rowStride,
    required bool quarterTurn,
    double share = 0.4,
  }) {
    int even(double v) => v.floor() & ~1;
    final w = quarterTurn ? even(width * share) : width & ~1;
    final h = quarterTurn ? height & ~1 : even(height * share);
    if (w < 2 || h < 2) return null;
    final left = quarterTurn ? (width - w) ~/ 2 : 0;
    final top = quarterTurn ? 0 : (height - h) ~/ 2;
    if ((top + h - 1) * rowStride + left + w > luma.length) return null;

    final out = Uint8List(w * h + w * h ~/ 2);
    for (var y = 0; y < h; y++) {
      final from = (top + y) * rowStride + left;
      out.setRange(y * w, (y + 1) * w, luma, from);
    }
    out.fillRange(w * h, out.length, 128);
    return PlateStrip(out, w, h);
  }
}
