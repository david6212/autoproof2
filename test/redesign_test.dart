import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bonnetcheck/app/theme.dart';
import 'package:bonnetcheck/core/theme/app_palette.dart';
import 'package:bonnetcheck/presentation/widgets/app_card.dart';
import 'package:bonnetcheck/presentation/widgets/fact_chip.dart';
import 'package:bonnetcheck/presentation/widgets/icon_tile.dart';
import 'package:bonnetcheck/presentation/widgets/message_ticks.dart';
import 'package:bonnetcheck/presentation/widgets/spec_tile.dart';

/// The 12/2026 redesign, pinned where it can silently undo itself.
void main() {
  double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  Future<BoxDecoration> cardDecoration(WidgetTester t, ThemeData theme,
      AppCard card) async {
    await t.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: card)));
    await t.pump(const Duration(milliseconds: 400));
    final box = t.widget<Container>(find
        .descendant(of: find.byType(AppCard), matching: find.byType(Container))
        .at(1));
    return box.decoration! as BoxDecoration;
  }

  group('the card', () {
    testWidgets('light: lifted by a shadow, no grey outline', (t) async {
      final d = await cardDecoration(
          t, AppTheme.light, const AppCard(child: Text('x')));
      expect(d.border, isNull);
      expect(d.boxShadow, isNotEmpty);
    });

    testWidgets('dark: outlined, because a shadow there is invisible',
        (t) async {
      final d = await cardDecoration(
          t, AppTheme.dark, const AppCard(child: Text('x')));
      expect(d.border, isNotNull);
    });

    testWidgets('a border the caller asked for is a signal, always drawn',
        (t) async {
      final d = await cardDecoration(t, AppTheme.light,
          const AppCard(borderColor: Colors.orange, child: Text('x')));
      expect((d.border! as Border).top.color, Colors.orange);
    });

    testWidgets('an unbordered card stays unbordered and unshadowed',
        (t) async {
      final d = await cardDecoration(t, AppTheme.light,
          const AppCard(bordered: false, child: Text('x')));
      expect(d.border, isNull);
      expect(d.boxShadow, isNull);
    });
  });

  group('the switch', () {
    for (final (name, theme, p) in [
      ('light', AppTheme.light, AppPalette.light),
      ('dark', AppTheme.dark, AppPalette.dark),
    ]) {
      test('$name: on is the fill green, never Material lavender', () {
        final track = theme.switchTheme.trackColor!;
        expect(track.resolve({WidgetState.selected}), p.tealFill);
        expect(theme.switchTheme.thumbColor!.resolve({}), p.onBrand);
        expect(theme.switchTheme.trackOutlineColor!.resolve({}),
            Colors.transparent);
      });

      test('$name: off is still visible against a card', () {
        final off = theme.switchTheme.trackColor!.resolve(<WidgetState>{})!;
        final onCard = Color.alphaBlend(off, p.surface);
        // A white thumb on a hairline-grey track vanished — that was the bug.
        expect(off, isNot(p.cardBorder));
        expect(contrast(onCard, p.onBrand), greaterThan(1.3), reason: name);
      });
    }
  });

  group('icon tiles', () {
    for (final (name, p) in [
      ('light', AppPalette.light),
      ('dark', AppPalette.dark),
    ]) {
      test('$name: the brand glyph reads on its own wash', () {
        expect(contrast(p.tealText2, p.tealLight), greaterThan(3.0));
        // The danger tile flips by theme — see dangerColors.
        final (bg, fg) = name == 'light'
            ? (p.errorRed, p.onBrand)
            : (p.errorBg, p.errorRed);
        expect(contrast(fg, bg), greaterThan(3.0));
      });
    }

    testWidgets('a painted mark is drawn at its own size, not stretched',
        (t) async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Center(
            child: IconTile(size: 40, child: SizedBox(width: 12, height: 12)),
          ),
        ),
      ));
      expect(t.getSize(find.byType(IconTile)), const Size(40, 40));
    });
  });

  test('the home header centres its icons, so the saved check is not '
      'stretched to the whole button', () {
    final src =
        File('lib/presentation/screens/buyer/home_screen.dart').readAsStringSync();
    final button = src.substring(src.indexOf('class _HeaderButton'));
    expect(button, contains('child: Center(\n              child: iconWidget ??'));
  });

  test('the guest garage asks with the same yellow plate as Home', () {
    final src =
        File('lib/presentation/widgets/guest_garage_intro.dart').readAsStringSync();
    expect(src, contains('PlateField(controller: _plate'));
    expect(src.contains("labelText: 'מספר רישוי'"), isFalse);
  });

  test('page titles are heavy and on the reading edge', () {
    final bar = AppTheme.light.appBarTheme;
    expect(bar.centerTitle, isFalse);
    expect(bar.titleTextStyle!.fontWeight, FontWeight.w800);
  });

  test('a field inside the home search pill draws no border of its own', () {
    final src =
        File('lib/presentation/screens/buyer/home_screen.dart').readAsStringSync();
    expect(src.contains('InputDecoration.collapsed('), isFalse);
    expect(src, contains('enabledBorder: InputBorder.none'));
  });

  testWidgets('the danger tile uses the pair the contrast test measured',
      (t) async {
    for (final (theme, p, want) in [
      (AppTheme.light, AppPalette.light, (AppPalette.light.errorRed, AppPalette.light.onBrand)),
      (AppTheme.dark, AppPalette.dark, (AppPalette.dark.errorBg, AppPalette.dark.errorRed)),
    ]) {
      late (Color, Color) got;
      await t.pumpWidget(MaterialApp(
        theme: theme,
        home: Builder(builder: (c) {
          got = dangerColors(c);
          return const SizedBox();
        }),
      ));
      await t.pump(const Duration(milliseconds: 400));
      expect(got, want, reason: '${p.surface}');
    }
  });

  group('pass 2 — the vehicle and listing pages', () {
    testWidgets('a spec tile leads with the value, beside a tinted icon',
        (t) async {
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SpecTile(
              icon: Icons.settings_outlined,
              label: 'תיבת הילוכים',
              value: 'אוטומטית'),
        ),
      ));
      expect(find.byType(IconTile), findsOneWidget);
      final value = t.widget<Text>(find.text('אוטומטית'));
      final label = t.widget<Text>(find.text('תיבת הילוכים'));
      expect(value.style!.fontWeight, FontWeight.w700);
      expect(label.style!.fontWeight, isNot(FontWeight.w700));
    });

    test('tabs: a heavy label over a short bar, no full-width grey rule', () {
      final tabs = AppTheme.light.tabBarTheme;
      expect(tabs.indicatorSize, TabBarIndicatorSize.label);
      expect(tabs.dividerColor, Colors.transparent);
      expect(tabs.labelStyle!.fontWeight, FontWeight.w800);
    });

    final listing = File('lib/presentation/screens/buyer/car_detail_screen.dart')
        .readAsStringSync();

    test('the listing\'s icon buttons are named and do not stretch the check',
        () {
      final round = listing.substring(listing.indexOf('class _RoundAction'));
      expect(round, contains('required this.tooltip'));
      expect(round, contains('Semantics('));
      expect(round, contains('child: Center(\n              child: iconWidget ??'));
      expect(listing, contains("tooltip: 'מכוני בדיקה לרכב הזה'"));
    });

    test('the price has its own line, so a long name cannot squeeze it', () {
      final title = listing.indexOf('Text(car.title,');
      final price = listing.indexOf('MoneyFormatter.format(car.price)', title);
      expect(title, greaterThan(0));
      expect(price, greaterThan(title));
      expect(listing.substring(title, price).contains('Row('), isFalse);
    });

    test('the findings still come before the photo', () {
      // Deliberate since the levels rewrite: the redesign restyled the page
      // and did not reorder it.
      expect(listing.indexOf('CarActiveWarnings('),
          lessThan(listing.indexOf('CarPhotoGallery(')));
    });
  });

  group('pass 3 — the car card and the way in', () {
    final card =
        File('lib/presentation/widgets/car_card_widget.dart').readAsStringSync();

    test('the card measures the very styles and padding it draws', () {
      // heightFor sizes the grid cell before the card exists; if the drawn
      // title or padding moved without it, the cell overflows.
      final measure = card.substring(card.indexOf('static double heightFor'),
          card.indexOf('static const _pad'));
      expect(measure, contains('line(_titleStyle)'));
      expect(measure, contains('2 * _pad'));
      expect(card, contains('padding: const EdgeInsets.all(_pad)'));
      expect('style: _titleStyle'.allMatches(card).length, 2,
          reason: 'title and price both use the measured style');
    });

    final login =
        File('lib/presentation/screens/auth/login_screen.dart').readAsStringSync();

    test('sign-in: the mark no longer takes half the screen', () {
      expect(login, contains('BrandLogo(size: 92, withWordmark: true)'));
      expect(login.contains('BrandLogo(size: 132'), isFalse);
    });

    test('sign-in: what an account adds is listed, and only in step one', () {
      // Uses, not the constructor: a use is followed by a line break, the
      // constructor by `{required`.
      expect('const _Gain(\n'.allMatches(login).length, 3);
      final gains = login.indexOf('const _Gain(\n');
      expect(login.lastIndexOf('if (!isCodeStep) ...[', gains),
          greaterThan(0));
      // Google stays the first button below them.
      expect(login.indexOf("label: 'המשיכו עם Google'"), greaterThan(gains));
    });

    test('phone verification scrolls instead of overflowing under the keyboard',
        () {
      final verify = File('lib/presentation/screens/verify/verify_phone_screen.dart')
          .readAsStringSync();
      final body = verify.substring(verify.indexOf('body: SafeArea('));
      expect(body.trimLeft(), contains('child: ListView('));
      expect(verify, contains('HeroIcon(icon: Icons.phone_iphone_rounded)'));
    });
  });

  group('pass 3 — chips', () {
    testWidgets('a plain fact chip is a readable fill in both themes',
        (t) async {
      for (final (theme, p) in [
        (AppTheme.light, AppPalette.light),
        (AppTheme.dark, AppPalette.dark),
      ]) {
        late Color fill;
        await t.pumpWidget(MaterialApp(
          theme: theme,
          home: Builder(builder: (c) {
            fill = FactChip.plainFill(c);
            return const SizedBox();
          }),
        ));
        await t.pump(const Duration(milliseconds: 400));
        expect(contrast(p.textMuted, fill), greaterThan(4.5),
            reason: '11.5px text on the chip, ${p.surface}');
      }
    });

    test('the selected category is white on the FILL green, never on teal', () {
      final home = File('lib/presentation/screens/buyer/home_screen.dart')
          .readAsStringSync();
      final chips = home.substring(home.indexOf("(selectedTypes.isEmpty && f == 'הכל')"));
      expect(chips, contains('isActive ? context.colors.tealFill'));
      expect(chips.contains('isActive ? context.colors.teal :'), isFalse);
      expect(chips, contains('selected: isActive'));
    });
  });

  group('pass 4 — chat and forms', () {
    final chat = File('lib/presentation/screens/shared/chat_screen.dart')
        .readAsStringSync();
    final bubble = File('lib/presentation/widgets/chat_bubble_widget.dart')
        .readAsStringSync();

    test('the chat header claims nothing about the person', () {
      // A tick beside "מוכר" reads as "verified seller". The app compares a
      // plate with the registry; it never checks who someone is.
      final header = chat.substring(chat.indexOf('class _Header'),
          chat.indexOf('class _InfoBanner'))
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(header.contains('Icons.verified'), isFalse);
      expect(header.contains('tealLight'), isFalse,
          reason: 'the bar is light now; tealLight on it is invisible');
    });

    test('the banner says what was not checked', () {
      expect(chat, contains('AppStrings.chatSafetyNote'));
    });

    test('own messages are white on the FILL green', () {
      expect(bubble, contains('isMine ? context.colors.tealFill'));
      expect(bubble.contains('isMine ? context.colors.teal :'), isFalse);
    });

    testWidgets('time and ticks on an own message read in both themes',
        (t) async {
      for (final (theme, p) in [
        (AppTheme.light, AppPalette.light),
        (AppTheme.dark, AppPalette.dark),
      ]) {
        late Color ink;
        await t.pumpWidget(MaterialApp(
          theme: theme,
          home: Builder(builder: (c) {
            ink = MessageTicks.onBubble(c);
            return const SizedBox();
          }),
        ));
        await t.pump(const Duration(milliseconds: 400));
        expect(contrast(Color.alphaBlend(ink, p.tealFill), p.tealFill),
            greaterThan(3.0),
            reason: 'was tealLight: dark green on green in dark mode');
      }
    });

    for (final f in ['add_service_screen', 'add_expense_screen']) {
      test('$f groups its fields and shares the date field', () {
        final src = File('lib/presentation/screens/buyer/$f.dart')
            .readAsStringSync();
        expect('FormSection('.allMatches(src).length, greaterThanOrEqualTo(2));
        expect(src, contains('DateField(date: _date, onTap: _pickDate)'));
        expect(src.contains('InputDecoration(labelText: \'תאריך\')'), isFalse);
      });
    }
  });

  group('pass 5 — the publish flow', () {
    final src = File('lib/presentation/screens/seller/create_listing_screen.dart')
        .readAsStringSync();

    test('all four steps use the one step title', () {
      // Formatting-proof: drop whitespace, then look for the call.
      final flat = src.replaceAll(RegExp(r'\s'), '');
      for (final t in ['הרכבשלכם', 'תמונותשלהרכב', 'פרטיהרכב', 'סקירהואישור']) {
        expect(flat, contains("_StepTitle('$t'"), reason: t);
      }
    });

    test('role choice and photo removal are named buttons', () {
      final role = src.substring(src.indexOf('class _RoleRow'), src.indexOf('class _InlineError'));
      expect(role, contains('selected: selected == entry.key'));
      final thumb = src.substring(src.indexOf('class _PhotoThumb'));
      expect(thumb, contains("tooltip: 'הסירו תמונה'"));
    });

    test('the price step is grouped', () {
      final details = src.substring(src.indexOf('class _StepDetailsState'), src.indexOf('class _ReadOnlyCarCard'));
      expect('FormSection('.allMatches(details).length, 2);
    });
  });

  group('pass 6 — my listing shows only numbers the app has', () {
    final mine = File('lib/presentation/screens/seller/my_listing_screen.dart')
        .readAsStringSync();
    final publish = File('lib/presentation/screens/seller/create_listing_screen.dart')
        .readAsStringSync();
    String code(String s) => s
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');

    // Views came back 12/2026, once something recorded them — see
    // listing_stats_test.dart. The empty counters must not.
    test('no counters for things nothing records', () {
      for (final src in [code(mine), code(publish)]) {
        expect(src.contains("'צפיות'"), isFalse);
        expect(src.contains("'מתעניינים'"), isFalse);
        expect(src.contains("'שמירות'"), isFalse);
      }
      expect(code(mine).contains('כאן יופיעו קונים'), isFalse,
          reason: 'a placeholder for a feature that does not exist');
    });

    test('the stats it does show are counted from real data', () {
      // The per-listing filter lives in the repository since 12/2026.
      expect(mine, contains('listingMessagersProvider(car.id)'));
      expect(mine, contains('listingViewsProvider(car.id)'));
      expect(
          File('lib/data/repositories/listing_stats_repository.dart')
              .readAsStringSync(),
          contains('c.carId == carId'));
      expect(mine, contains("'\${car.serviceCount}'"));
    });
  });

  group('pass 7 — seller home', () {
    final src = File('lib/presentation/screens/seller/seller_home_screen.dart')
        .readAsStringSync();
    final code = src
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');

    test('tips give advice, not unmeasured statistics or fear', () {
      expect(code.contains('פי 3'), isFalse,
          reason: 'the app does not count views; nobody measured this');
      expect(code.contains('לאבד'), isFalse, reason: 'loss framing is off-limits');
    });

    test('nobody is greeted by a role', () {
      expect(code.contains(": 'מוכר'"), isFalse);
    });

    test('the listing card ripples inside the card', () {
      final card = code.substring(code.indexOf('class _ActiveListingCard'));
      expect(card.contains('InkWell('), isFalse);
      expect(card, contains("onTap: () => context.go('/seller/listing')"));
    });
  });
}
