import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/utils/date_formatter.dart';
import '../../core/utils/money_formatter.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import '../../data/models/service_record.dart';
import 'app_card.dart';
import 'icon_tile.dart';

/// A vehicle's service history, newest first.
///
/// **The owner may edit a record. Nobody may delete one**, and that half is
/// still the feature: fixing a wrong figure leaves a history, erasing an
/// inconvenient service does not. If a future change adds a delete action
/// here, the "תיק מתועד" badge stops meaning anything.
///
/// An edited record carries a visible mark and the date it changed. That mark
/// is what an editable history costs, and it is not optional — without it the
/// list would be a log that quietly rewrote itself while still being shown to
/// buyers as evidence.
///
/// [onEdit] is null in the buyer's view — a buyer reads the history, they do
/// not write to it. [onCorrect] predates editing and is kept for the records
/// written while it was the only way to fix one.
class ServiceTimeline extends StatelessWidget {
  const ServiceTimeline({
    super.key,
    required this.records,
    this.onCorrect,
    this.onEdit,
    this.showFooter = true,
    this.only,
    this.onOpenReceipt,
    this.onToggleReceiptShare,
    this.onOpenSharedReceipt,
  });

  final List<ServiceRecord> records;
  final void Function(ServiceRecord record)? onCorrect;
  final void Function(ServiceRecord record)? onEdit;

  /// Opens the receipt image. **Null for a buyer, and that is the security
  /// half of it**: the bytes live in a `file` subcollection the rules keep to
  /// the owner, so a button offered to anyone else would open a permission
  /// error. The record itself stays readable — the history is the point of a
  /// passport; the invoice, with a name and often an address on it, is not.
  final void Function(ServiceRecord record)? onOpenReceipt;

  /// The owner's switch for showing a receipt to buyers. Owner only.
  final void Function(ServiceRecord record, bool share)? onToggleReceiptShare;

  /// The buyer's way in to a receipt the owner chose to show — the redacted
  /// copy, the only receipt file the rules let a buyer read. Offered on a
  /// record only when [ServiceRecord.buyerCanSeeReceipt].
  final void Function(ServiceRecord record)? onOpenSharedReceipt;

  /// The line explaining why nothing here can be edited. Shown to owners and
  /// to buyers alike — for the buyer it is the whole reason to trust the list.
  final bool showFooter;

  /// Show one kind of service. [records] stays whole, so a correction of
  /// another kind still marks the record it replaced.
  final ServiceType? only;

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) return const SizedBox.shrink();

    // Which records have been corrected, so the original can say so.
    final correctedIds = <String>{
      for (final r in records)
        if (r.correctsServiceId != null) r.correctsServiceId!,
    };

    final years = <int, List<ServiceRecord>>{};
    for (final r in records) {
      if (only != null && r.type != only) continue;
      (years[r.date.year] ??= []).add(r);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final MapEntry(key: year, value: ofYear) in years.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpace.xs, 0, AppSpace.xs, AppSpace.sm),
            child: Row(
              children: [
                Expanded(child: Text('$year', style: AppText.subtitle)),
                Text(
                  ofYear.length == 1 ? 'רשומה אחת' : '${ofYear.length} רשומות',
                  style: context.text.caption,
                ),
              ],
            ),
          ),
          AppCard(
            child: Column(
              children: [
                for (final (i, r) in ofYear.indexed) ...[
                  if (i > 0)
                    Divider(
                        height: AppSpace.xl * 1.5,
                        color: context.colors.cardBorder),
                  _ServiceRow(
                    record: r,
                    sincePrevious: sinceLastRoutine(records, r),
                    wasCorrected: correctedIds.contains(r.id),
                    onCorrect: onCorrect,
                    onEdit: onEdit,
                    onOpenReceipt: onOpenReceipt,
                    onToggleReceiptShare: onToggleReceiptShare,
                    onOpenSharedReceipt: onOpenSharedReceipt,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.lg),
        ],
        if (showFooter) ...[
          Text(
            'רשומה שעודכנה מסומנת ומציינת מתי. מחיקה אינה אפשרית. '
            'הרשומות הוזנו על ידי בעל הרכב ולא אומתו על ידי BonnetCheck.',
            style: context.text.caption,
          ),
        ],
      ],
    );
  }
}

/// How far the car went between two routine services, which is the question a
/// service history exists to answer. Null for anything else, for the first
/// one, and when the mileage between them does not add up.
String? sinceLastRoutine(List<ServiceRecord> records, ServiceRecord record) {
  if (record.type != ServiceType.routine) return null;
  final replaced = {for (final r in records) r.correctsServiceId};
  if (replaced.contains(record.id)) return null;

  ServiceRecord? previous;
  for (final r in records) {
    if (r.type != ServiceType.routine || replaced.contains(r.id)) continue;
    if (!r.date.isBefore(record.date)) continue;
    if (previous == null || r.date.isAfter(previous.date)) previous = r;
  }
  if (previous == null || previous.km <= 0 || record.km <= previous.km) {
    return null;
  }

  final km = MoneyFormatter.thousands(record.km - previous.km);
  final months = record.date.difference(previous.date).inDays ~/ 30;
  final time = months == 0
      ? ''
      : months == 1
          ? ' וחודש'
          : ' ו-$months חודשים';
  return '$km ק"מ$time אחרי הטיפול התקופתי הקודם';
}

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    required this.record,
    required this.wasCorrected,
    this.sincePrevious,
    this.onCorrect,
    this.onEdit,
    this.onOpenReceipt,
    this.onToggleReceiptShare,
    this.onOpenSharedReceipt,
  });

  final ServiceRecord record;
  final bool wasCorrected;
  final String? sincePrevious;
  final void Function(ServiceRecord record)? onCorrect;
  final void Function(ServiceRecord record)? onEdit;
  final void Function(ServiceRecord record)? onOpenReceipt;
  final void Function(ServiceRecord record, bool share)? onToggleReceiptShare;
  final void Function(ServiceRecord record)? onOpenSharedReceipt;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ownReceipt = record.hasReceipt && onOpenReceipt != null;
    final canShare = record.hasReceipt && onToggleReceiptShare != null;
    final buyerReceipt =
        record.buyerCanSeeReceipt && onOpenSharedReceipt != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconTile(icon: _iconFor(record.type), size: 36),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Text(
                record.title.isEmpty ? record.type.label : record.title,
                style: AppText.subtitle,
              ),
            ),
            if (record.cost > 0)
              Text(MoneyFormatter.format(record.cost),
                  style: AppText.subtitle),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        // The garage's name is a link when the owner picked it from the
        // directory, and plain text when they typed it. Most records will
        // be plain text, and that is fine — a record without a garage page
        // is a complete record.
        Row(
          children: [
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${_dateOf(record.date)} · ${MoneyFormatter.thousands(record.km)} ק"מ'
                    '${record.placeId == null && record.garageName != null ? ' · ${record.garageName}' : ''}',
                    style: context.text.caption,
                  ),
                  if (record.placeId != null && record.garageName != null)
                    InkWell(
                      onTap: () => context.push('/place/${record.placeId}'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('· ', style: context.text.caption),
                            Flexible(
                              child: Text(
                                record.garageName!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.caption.copyWith(
                                  color: colors.tealText2,
                                  decoration: TextDecoration.underline,
                                  decorationStyle: TextDecorationStyle.dotted,
                                  decorationColor: colors.tealText2,
                                ),
                              ),
                            ),
                            Icon(Icons.chevron_right,
                                size: 14, color: colors.tealText2),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (onEdit != null)
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('ערכו'),
                onPressed: () => onEdit!(record),
              ),
          ],
        ),
        if (sincePrevious != null) ...[
          const SizedBox(height: AppSpace.xxs),
          Text(sincePrevious!, style: context.text.caption),
        ],
        if (record.notes != null && record.notes!.isNotEmpty) ...[
          const SizedBox(height: AppSpace.sm),
          Text(record.notes!, style: AppText.bodySm),
        ],
        if (record.isCorrection) ...[
          const SizedBox(height: AppSpace.sm),
          _Tag(
            text: 'תיקון לרשומה קודמת',
            color: colors.warnText,
            background: colors.warnBg,
          ),
        ],
        if (wasCorrected) ...[
          const SizedBox(height: AppSpace.sm),
          _Tag(
            text: 'נוסף תיקון לרשומה זו',
            color: colors.warnText,
            background: colors.warnBg,
          ),
        ],
        // What an editable history costs. A buyer is entitled to know
        // which entries changed after they were written, and when.
        if (record.wasEdited) ...[
          const SizedBox(height: AppSpace.sm),
          _Tag(
            text: 'עודכנה ב-${DateFormatter.format(record.editedAt!)}',
            color: colors.textMuted,
            background: colors.background,
          ),
        ],
        if (ownReceipt || buyerReceipt) ...[
          const SizedBox(height: AppSpace.sm),
          Row(
            children: [
              if (ownReceipt)
                TextButton.icon(
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: const Text('קבלה'),
                  onPressed: () => onOpenReceipt!(record),
                ),
              if (buyerReceipt)
                TextButton.icon(
                  icon: const Icon(Icons.receipt_long_outlined, size: 18),
                  label: const Text('תמונת החשבונית'),
                  onPressed: () => onOpenSharedReceipt!(record),
                ),
            ],
          ),
        ],
        // The owner's switch, on its own line so its state is read as a
        // sentence: this receipt is private / is shown to buyers.
        if (canShare)
          Row(
            children: [
              Expanded(
                child: Text(
                  record.receiptShared
                      ? 'החשבונית מוצגת לקונים, בעותק שבו הסתרתם פרטים'
                      : 'החשבונית פרטית',
                  style: AppText.bodySm.copyWith(
                    color: record.receiptShared
                        ? colors.tealText
                        : colors.textMuted,
                  ),
                ),
              ),
              Switch(
                value: record.receiptShared,
                onChanged: (v) => onToggleReceiptShare!(record, v),
              ),
            ],
          ),
      ],
    );
  }

  static IconData _iconFor(ServiceType type) => switch (type) {
        ServiceType.routine => Icons.build_outlined,
        ServiceType.repair => Icons.handyman_outlined,
        ServiceType.tires => Icons.tire_repair,
        ServiceType.brakes => Icons.disc_full_outlined,
        ServiceType.timingBelt => Icons.settings_outlined,
        ServiceType.test => Icons.fact_check_outlined,
        ServiceType.insurance => Icons.shield_outlined,
        ServiceType.other => Icons.more_horiz,
      };
}

class _Tag extends StatelessWidget {
  const _Tag({
    required this.text,
    required this.color,
    required this.background,
  });

  final String text;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xxs,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppRadius.xs),
        ),
        child: Text(
          text,
          style: AppText.bodySm.copyWith(color: color),
        ),
      );
}

String _dateOf(DateTime d) => DateFormatter.format(d);
