import 'dart:io';

import 'package:bonnetcheck/core/constants/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

/// The landing page's claims, as audited on 09/12/2026 against the code.
///
/// Each of these was on the page and was not true — or no longer true once
/// the app became plate-first and the marketplace became "coming soon".
void main() {
  final page = File('landing/index.html').readAsStringSync();

  test('no owner count: the public registry has none', () {
    // Only the current ownership type is in the registry. The "hand" on a
    // listing is typed by the seller.
    expect(page.contains('מספר בעלים'), isFalse);
    expect(page, contains('המרשם הציבורי לא מפרט כמה בעלים היו לרכב'));
  });

  test('the odometer is compared, not guaranteed', () {
    // The seller is warned and may still publish; and 7-digit plates have no
    // official reading at all.
    expect(page.contains('אינו נמוך מהקריאה הרשמית'), isFalse);
    expect(page, contains('מול הקריאה הרשמית, כשיש כזו'));
  });

  test('visitors reporting on a car is claimed only while the app has it', () {
    // Off since 26/12/2026. The seller tile went with it: that report left
    // the app on 24/08/2026 and the page kept promising it.
    expect(page.contains('הערות עובדתיות'), isFalse);
    expect(page.contains('מי המוכר שפגשו'), isFalse);
    expect(page, contains('היסטוריית פרסום'));
    const on = AppConfig.visitorNotesEnabled;
    expect(page.contains('סימונים מתוך רשימה סגורה'), on);
    expect(page.contains('אין שדה טקסט חופשי'), on);
    expect(page.contains('קונים שכבר היו לראות'), on);
    expect(page.contains('קונים שכבר ראו'), on);
    expect(page.contains('אי אפשר להוסיף הערות או תגובות למודעה'), !on);
  });

  test('the page does not say the marketplace is open while asking sellers to wait', () {
    expect(page, contains('בקרוב · קנייה ומכירה'));
    expect(page.contains('פתחו את המודעה הבאה שאתם שוקלים'), isFalse);
    expect(page.contains('מצליב כל מודעת רכב'), isFalse);
  });

  test('the phone shows today\'s app, not the old listings home', () {
    final phones = page.substring(
        page.indexOf('<div class="phones"'), page.indexOf('<section', page.indexOf('<div class="phones"')));
    expect(phones.contains('חפש יצרן, דגם או אזור'), isFalse);
    expect(phones, contains('הרכב שלי'));
  });

  test('every section the nav points at exists', () {
    for (final m in RegExp(r'<nav class="nav__links">([\s\S]*?)</nav>')
        .firstMatch(page)!
        .group(1)!
        .split('href="#')
        .skip(1)) {
      final id = m.substring(0, m.indexOf('"'));
      expect(page, contains('id="$id"'), reason: id);
    }
  });

  test('the sample answer says it is a sample, twice', () {
    // Made-up figures in a card styled exactly like a real answer. It must
    // never be mistaken for one.
    final sample = page.substring(page.indexOf('<figure class="sample"'),
        page.indexOf('</figure>', page.indexOf('<figure class="sample"')));
    expect(sample, contains('דוגמה · כך נראית תשובה'));
    expect(sample, contains('להמחשה בלבד'));
  });

  test('the numbers strip says only what is true', () {
    // 4.2M vehicles in the registry dataset; five per-vehicle datasets
    // (dataset_count_test pins five); free.
    expect(page, contains('<b>4 מיליון+</b>'));
    expect(page, contains('<b>5</b><span>מאגרים של משרד התחבורה'));
  });

  test('the playing check in the hero says it is a demo', () {
    final demo = page.substring(page.indexOf('<div class="demo">'),
        page.indexOf('<span class="demo__tag">'));
    expect(page, contains('<span class="demo__tag">הדגמה</span>'));
    // Same made-up car as the sample card, so the page tells one story.
    expect(demo, contains('מאזדה 3 · 2019'));
    expect(demo, contains('84,212'));
    // With motion off it must still show the answer: the global rule turns
    // every animation off, and the resting styles are the final frame.
    expect(page, contains('@media (prefers-reduced-motion:reduce){*{animation:none!important'));
  });

  test('photos are served from our own host, credited, and described', () {
    // Hotlinking images.unsplash.com would hand every visitor's IP to a
    // third party the privacy policy does not name.
    expect(page.contains('images.unsplash.com'), isFalse);
    final imgs = RegExp(r'<img class="photo[^>]*>').allMatches(page).toList();
    expect(imgs, isNotEmpty);
    for (final m in imgs) {
      final tag = m.group(0)!;
      final src = RegExp(r'src="(/img/[^"]+)"').firstMatch(tag)!.group(1)!;
      expect(File('landing$src').existsSync(), isTrue, reason: src);
      expect(RegExp(r'alt="[^"]{8,}"').hasMatch(tag), isTrue, reason: src);
    }
    expect(File('landing/img/drive-sunset.webp').existsSync(), isTrue);
    expect(page, contains('ב‑Unsplash'));
  });
}
