import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// The site wears the app's design: its greens, its type, its real screens.
void main() {
  final page = File('landing/index.html').readAsStringSync();
  final others = [
    'landing/install/index.html',
    'landing/delete-account/index.html',
    'tool/gen_legal.dart',
  ].map((p) => File(p).readAsStringSync()).toList();

  double lum(int rgb) {
    double f(int c) {
      final v = c / 255;
      return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
    }

    return 0.2126 * f(rgb >> 16) +
        0.7152 * f(rgb >> 8 & 255) +
        0.0722 * f(rgb & 255);
  }

  double contrast(int a, int b) {
    final x = lum(a), y = lum(b);
    return (max(x, y) + 0.05) / (min(x, y) + 0.05);
  }

  int token(String name) => int.parse(
      RegExp('--$name:#([0-9A-F]{6})').firstMatch(page)![1]!,
      radix: 16);

  test('a filled button is the app\'s green, and white reads on it', () {
    expect(token('fill'), 0x1E6B45);
    expect(contrast(token('fill'), 0xFFFFFF), greaterThan(4.5));
    expect(contrast(token('fill-hover'), 0xFFFFFF), greaterThan(4.5));
    expect(page, contains('.btn--go{background:var(--fill)'));
    expect(contrast(token('brand'), token('ground')), greaterThan(4.5));
  });

  test('every page shares the green and the page colour', () {
    for (final p in [page, ...others]) {
      expect(p, contains('content="#1E6B45"'));
      expect(p, contains('#F3F6F4'));
      expect(p, contains('#12442B'));
    }
  });

  // The subset files that shipped before held no Hebrew at all: the page asked
  // for Heebo and Windows drew every heading in Times New Roman.
  test('the fonts the pages load can draw Hebrew', () {
    final asked = {
      for (final p in [page, ...others])
        for (final m in RegExp(r"/fonts/(heebo-[a-z]+\.\w+)").allMatches(p))
          m[1]!
    };
    expect(asked, isNotEmpty);
    for (final name in asked) {
      final chars = _characters(File('landing/fonts/$name').readAsBytesSync());
      for (final c in 'אבגדהוזחטיכלמנסעפצקרשתךםןףץ0123456789₪'.runes) {
        expect(chars, contains(c), reason: '$name ${String.fromCharCode(c)}');
      }
    }
  });

  test('the app screens on the page exist and say they are examples', () {
    final shots = RegExp(r'/img/(app-[a-z-]+\.webp)').allMatches(page).toList();
    expect(shots, hasLength(4));
    for (final m in shots) {
      expect(File('landing/img/${m[1]}').existsSync(), isTrue);
    }
    expect(page, contains('עם נתונים לדוגמה'));
    expect(File('landing/img/share.png').existsSync(), isTrue);
  });

  test('it does not promise that a service record cannot be edited', () {
    // It can: the app marks it "עודכנה ב-". Only deleting is impossible.
    expect(page, isNot(contains('לא משתנה בדיעבד')));
  });
}

/// The code points in a TrueType file's format 4 character map.
Set<int> _characters(Uint8List bytes) {
  final d = ByteData.sublistView(bytes);
  int u16(int o) => d.getUint16(o);
  int u32(int o) => d.getUint32(o);
  var cmap = 0;
  for (var i = 0; i < u16(4); i++) {
    final o = 12 + i * 16;
    if (String.fromCharCodes(bytes, o, o + 4) == 'cmap') cmap = u32(o + 8);
  }
  final out = <int>{};
  for (var i = 0; i < u16(cmap + 2); i++) {
    final t = cmap + u32(cmap + 4 + i * 8 + 4);
    if (u16(t) != 4) continue;
    final segments = u16(t + 6) ~/ 2;
    for (var s = 0; s < segments; s++) {
      final end = u16(t + 14 + s * 2);
      final start = u16(t + 16 + segments * 2 + s * 2);
      for (var c = start; c <= end && c != 0xFFFF; c++) {
        out.add(c);
      }
    }
  }
  return out;
}
