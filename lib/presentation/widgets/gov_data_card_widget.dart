import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../core/theme/app_palette.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_dimens.dart';
import '../../core/utils/date_formatter.dart';
import '../../core/utils/plate_formatter.dart';
import '../../data/models/gov_data_model.dart';
import '../../core/theme/app_text.dart';
import 'app_card.dart';
import 'icon_tile.dart';
import 'spec_tile.dart';

/// Displays official government vehicle data: what the car is and who says so,
/// then the findings, then the figures, then every field.
class GovDataCard extends StatelessWidget {
  const GovDataCard({super.key, required this.data});

  final GovData data;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpace.md);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(data: data),
        gap,
        _ValidityStrip(expiry: data.licenseExpiry),
        // Critical: vehicle scrapped / finally cancelled.
        if (data.offRoad) ...[
          _Finding(
            tone: _Tone.bad,
            icon: Icons.block,
            text: data.offRoadDate.isEmpty
                ? 'הרכב ירד מהכביש / בוטל סופית'
                : 'הרכב ירד מהכביש / בוטל סופית · ${data.offRoadDate}',
          ),
          gap,
        ],
        // High-priority flags from the history + recall datasets.
        if (data.recalls.isNotEmpty) ...[
          _RecallBanner(recalls: data.recalls),
          gap,
        ],
        if (data.structuralChange) ...[
          const _Finding(
            tone: _Tone.bad,
            icon: Icons.warning_amber_rounded,
            text: 'בוצע שינוי מבנה ברכב (מדווח למשרד התחבורה)',
          ),
          gap,
        ],
        _UsageBanner(data: data),
        _Unanswered(data: data),
        // Always present, saying which of four answers the registry gave.
        // It used to vanish when there was no reading, which read as the app
        // failing; and it printed "0 ק"מ" for a car never tested yet.
        _OdometerCard(data: data),
        gap,
        _StatsGrid(data: data),
        gap,
        _FullSpecs(data: data),
        const SizedBox(height: AppSpace.lg),
        Text(
          AppStrings.govDisclaimer,
          textAlign: TextAlign.center,
          style: context.text.captionSubtle,
        ),
        const SizedBox(height: AppSpace.xs),
        // Under the figures, not in a policy nobody opens. An open dataset can
        // be incomplete and is not an official confirmation — a reader who
        // takes it for one is the reader this app exists to protect.
        Text(
          AppStrings.registrySourceNote,
          textAlign: TextAlign.center,
          style: context.text.micro,
        ),
      ],
    );
  }
}

/// How a finding reads on its own.
enum _Tone { good, warn, bad }

/// One finding on a tinted band.
///
/// The words are in the ordinary ink, not in the tone's colour: the light
/// theme's red on its own pink is about 3:1, and these are the lines a buyer
/// most needs to be able to read. The icon and the band carry the tone.
class _Finding extends StatelessWidget {
  const _Finding({
    required this.tone,
    required this.icon,
    required this.text,
    this.details = const [],
  });

  final _Tone tone;
  final IconData icon;
  final String text;
  final List<String> details;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, iconColor, ink) = switch (tone) {
      _Tone.good => (c.tealLight, c.tealText2, c.tealText),
      _Tone.warn => (c.warnBg, c.warnText, c.warnText),
      _Tone.bad => (c.errorBg, c.errorRed, c.textPrimary),
    };
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (tone == _Tone.bad)
            IconTile(icon: icon, tone: IconTileTone.danger, size: 30)
          else
            SizedBox(
                width: 30, height: 30, child: Icon(icon, color: iconColor)),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text,
                      style: AppText.body
                          .copyWith(color: ink, fontWeight: FontWeight.w700)),
                  for (final d in details) ...[
                    const SizedBox(height: AppSpace.xs),
                    Text(d, style: AppText.bodySm.copyWith(color: ink)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The datasets that did not reply.
///
/// Everything above is silent when there is nothing to report, so without
/// this a recall list that never answered looked the same as a car with no
/// open recalls — and the reader would take the silence for a clean check.
class _Unanswered extends StatelessWidget {
  const _Unanswered({required this.data});
  final GovData data;

  @override
  Widget build(BuildContext context) {
    final missing = [
      if (!data.answered(GovDataset.recalls)) 'קריאות שירות פתוחות (ריקול)',
      if (!data.answered(GovDataset.offRoad)) 'ירידה מהכביש',
      if (!data.answered(GovDataset.history)) 'היסטוריית הטסטים ושינוי מבנה',
    ];
    if (missing.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: _Finding(
        tone: _Tone.warn,
        icon: Icons.cloud_off_outlined,
        text: 'חלק מהמאגרים לא ענו',
        details: [
          for (final m in missing) '• $m',
          'מה שלא נענה לא נבדק, ולכן אינו מופיע כאן.',
        ],
      ),
    );
  }
}

/// Official odometer reading from the last annual test — a key anti-fraud
/// signal for used-car buyers.
///
/// The reading lives in a separate dataset ("ק"מ בטסט אחרון") that does not
/// cover every car: in a sample of the registry (07/12/2026) no seven-digit
/// plate had a record at all. So the card has four states, and only one of
/// them is a number:
/// - a reading above zero: the number;
/// - zero: the dataset's way of saying the car has not been tested yet;
/// - no record: the public dataset has no reading for this car;
/// - the dataset did not answer: we could not ask, which is not "no record".
class _OdometerCard extends StatelessWidget {
  const _OdometerCard({required this.data});
  final GovData data;

  static final _fmt = NumberFormat('#,###', 'en');

  static const notTestedYet = 'עדיין לא נרשמה קריאה — הרכב טרם עבר טסט';
  static const noRecord =
      'במאגר הציבורי של משרד התחבורה אין קריאת מד אוץ לרכב הזה';
  static const notAnswered = 'לא הצלחנו לקבל כרגע את קריאת מד האוץ מהמאגר';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final km = data.lastTestKm;
    final reading = km != null && km > 0;
    final String? note = reading
        ? null
        : km == 0
            ? notTestedYet
            : data.answered(GovDataset.history)
                ? noRecord
                : notAnswered;

    return AppCard(
      child: Row(
        children: [
          const IconTile(icon: Icons.speed, size: 42),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('מד אוץ רשמי (בטסט האחרון)',
                    style: context.text.bodySmMuted),
                const SizedBox(height: 2),
                if (reading)
                  Text('${_fmt.format(km)} ק"מ',
                      style: AppText.h3.copyWith(
                          fontWeight: FontWeight.w800, color: c.tealText)),
                if (note != null) Text(note, style: AppText.bodySm),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lists open manufacturer recalls (service calls not yet performed).
class _RecallBanner extends StatelessWidget {
  const _RecallBanner({required this.recalls});
  final List<RecallItem> recalls;

  static const _shown = 4;

  @override
  Widget build(BuildContext context) {
    final more = recalls.length - _shown;
    return _Finding(
      tone: _Tone.bad,
      icon: Icons.campaign_outlined,
      text: 'ריקול פתוח · '
          '${recalls.length == 1 ? 'קריאת שירות אחת שלא בוצעה' : '${recalls.length} קריאות שירות שלא בוצעו'}',
      details: [
        for (final r in recalls.take(_shown))
          '• ${r.system.isNotEmpty ? '${r.system}: ' : ''}${r.description}',
        // The count in the heading and the lines under it have to agree.
        if (more == 1) 'ועוד קריאה אחת',
        if (more > 1) 'ועוד $more קריאות',
      ],
    );
  }
}

/// Keeps the shape of a VIN and none of it.
///
/// Shown rather than dropped, so the reader can see the registry holds one —
/// the same reasoning as the masked plate.
String _maskVin(String vin) {
  final v = vin.trim();
  if (v.isEmpty) return '';
  return '*' * v.length;
}

/// What the car is, and — in the same block, so it cannot be scrolled apart
/// from it — that the registry is the one saying so.
class _Header extends StatelessWidget {
  const _Header({required this.data});

  final GovData data;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // Not `tealLight`: in the dark theme that is a dark green, and this line
    // disappeared into the panel.
    final soft = c.onBrand.withValues(alpha: 0.85);
    final facts = [
      if (data.year > 0) '${data.year}',
      if (data.color.isNotEmpty) data.color,
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(AppSpace.xl),
      decoration: BoxDecoration(
        color: c.tealDark,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance, color: soft, size: 15),
              const SizedBox(width: 6),
              Expanded(
                child: Text('נתונים רשמיים · משרד התחבורה',
                    style: AppText.bodySm
                        .copyWith(color: soft, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            data.title,
            style: AppText.h2
                .copyWith(color: c.onBrand, fontWeight: FontWeight.w800),
          ),
          if (facts.isNotEmpty)
            Text(facts, style: AppText.body.copyWith(color: soft)),
          const SizedBox(height: AppSpace.md),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              _Chip(text: PlateFormatter.masked(data.plate)),
              if (data.fuelType.isNotEmpty) _Chip(text: data.fuelType),
              if (data.trim.isNotEmpty) _Chip(text: data.trim),
            ],
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: context.colors.onBrand.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        text,
        style: TextStyle(color: context.colors.onBrand, fontSize: 12.5),
      ),
    );
  }
}

/// Computes and shows whether the vehicle's license (annual test) is currently
/// valid, based on the official expiry date. This is the "is it road-legal
/// right now" signal a buyer cares about most.
class _ValidityStrip extends StatelessWidget {
  const _ValidityStrip({required this.expiry});
  final DateTime? expiry;

  @override
  Widget build(BuildContext context) {
    if (expiry == null) {
      return const SizedBox.shrink();
    }

    final days = DateFormatter.daysUntil(expiry!);
    final date = DateFormatter.format(expiry!);

    // Green when valid, amber inside the last 30 days, red once it has passed.
    final (tone, icon, label) = switch (days) {
      < 0 => (_Tone.bad, Icons.event_busy, 'הרישיון פג ב-$date'),
      0 => (_Tone.warn, Icons.access_time, 'הרישיון בתוקף עד היום · $date'),
      <= 30 => (
          _Tone.warn,
          Icons.access_time,
          days == 1
              ? 'הרישיון בתוקף עד מחר · $date'
              : 'הרישיון פג בעוד $days ימים · $date'
        ),
      _ => (_Tone.good, Icons.check_circle, 'רישיון בתוקף · עד $date'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: _Finding(tone: tone, icon: icon, text: label),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.data});
  final GovData data;

  @override
  Widget build(BuildContext context) {
    String or(String v) => v.isEmpty ? '—' : v;
    return SpecTileGrid(
      tiles: [
        SpecTile(
            icon: Icons.person_outline,
            label: 'בעלות',
            value: or(data.ownershipType)),
        SpecTile(
            icon: Icons.fact_check_outlined,
            label: 'טסט אחרון',
            value: data.lastTestDisplay),
        SpecTile(
            icon: Icons.event_outlined,
            label: 'תוקף רישיון',
            value: data.licenseExpiryDisplay),
        SpecTile(
            icon: Icons.shield_outlined,
            label: 'אבזור בטיחותי',
            value: or(data.safetyRating ?? '')),
      ],
    );
  }
}

/// Full table of every field the Ministry of Transport provides.
class _FullSpecs extends StatelessWidget {
  const _FullSpecs({required this.data});
  final GovData data;

  @override
  Widget build(BuildContext context) {
    // (label, value, ltr?) — only non-empty rows are shown.
    final rows = <(String, String, bool)>[
      ('יצרן', data.make, false),
      ('דגם מסחרי',
          data.commercialName.isNotEmpty ? data.commercialName : data.model,
          true),
      ('קוד דגם', data.model, true),
      ('רמת גימור', data.trim, true),
      ('שנת ייצור', data.year > 0 ? '${data.year}' : '', false),
      ('עלייה לכביש', data.firstOnRoadDisplay, false),
      ('צבע', data.color, false),
      ('סוג דלק', data.fuelType, false),
      ('דגם מנוע', data.engineModel, true),
      ('קבוצת זיהום', data.pollutionGroup, false),
      ('בעלות', data.ownershipType, false),
      ('מקוריות', data.originality, false),
      ('רישום ראשון', data.firstRegistration, false),
      ('שינוי צבע רשום', data.colorChanged ? 'כן' : '', false),
      ('שינוי צמיגים רשום', data.tireChanged ? 'כן' : '', false),
      // A disability parking tag is issued to a PERSON on health grounds. It
      // is not shown here, and since 22/08/2026 it is not fetched either —
      // choosing not to display health data is not the same as not collecting
      // it. The dataset id was removed from ApiConstants.
      ('טסט אחרון', data.lastTestDisplay, false),
      ('תוקף רישיון', data.licenseExpiryDisplay, false),
      ('רמת אבזור בטיחותי', data.safetyRating ?? '', false),
      ('צמיג קדמי', data.frontTire, true),
      ('צמיג אחורי', data.rearTire, true),
      // The VIN is masked for everyone. It is a stronger and more permanent
      // identifier than the plate — which this app already stars out — and it
      // is the key input to plate cloning. An owner who needs it has it
      // printed on their vehicle licence.
      ('מספר שלדה', _maskVin(data.chassis), true),
    ].where((r) => r.$2.isNotEmpty && r.$2 != '—').toList();

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('כל הפרטים הרשמיים',
              style: AppText.title.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: AppSpace.sm),
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: context.colors.cardBorder),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                      flex: 2,
                      child: Text(r.$1, style: context.text.bodySmMuted)),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    flex: 3,
                    child: Text(
                      r.$2,
                      // The trailing edge of the row in both cases: `end`
                      // would follow the Latin value to the other side.
                      textAlign: TextAlign.left,
                      textDirection:
                          r.$3 ? TextDirection.ltr : TextDirection.rtl,
                      style:
                          AppText.bodySm.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Who the registry says owns the car. Says nothing when the registry did:
/// a blank field used to come out as "commercial use", a finding nobody made.
class _UsageBanner extends StatelessWidget {
  const _UsageBanner({required this.data});
  final GovData data;

  @override
  Widget build(BuildContext context) {
    if (data.ownershipType.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: data.isPrivate
          ? const _Finding(
              tone: _Tone.good,
              icon: Icons.person_outline,
              text: 'רשום בבעלות פרטית')
          : _Finding(
              tone: _Tone.warn,
              icon: Icons.business_center_outlined,
              text: 'הבעלות הרשומה אינה פרטית: ${data.ownershipType}'),
    );
  }
}
