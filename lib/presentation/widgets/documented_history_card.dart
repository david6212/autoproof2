import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import '../../data/models/car_model.dart';
import '../../data/models/service_record.dart';
import '../../data/models/vehicle.dart';
import '../providers/vehicle_provider.dart';
import 'app_card.dart';
import 'document_list.dart';
import 'receipt_viewer.dart';
import 'service_timeline.dart';

/// The seller's service history and shared documents, on the listing.
///
/// Renders nothing at all when the listing did not come from a passport, which
/// is most of them. That absence is deliberately silent: a card saying "this
/// seller kept no records" would be an accusation, and the seller may have a
/// full paper folder in the glovebox. The badge rewards documentation; it does
/// not punish its absence.
class DocumentedHistoryCard extends ConsumerWidget {
  const DocumentedHistoryCard({super.key, required this.car});

  final CarModel car;

  /// How much the seller documented, in the largest unit that is still true.
  ///
  /// It read "לאורך 48 חודשים" before, which nobody hears as four years — and
  /// four years of receipts is exactly what a buyer is being asked to value.
  static String _summary(int records, int months) {
    final count =
        records == 1 ? 'רשומה אחת שתועדה על ידי הבעלים'
            : '$records רשומות שתועדו על ידי הבעלים';
    final span = DocumentedProgress(records: records, months: months).spanLabel;
    return span.isEmpty ? count : '$count לאורך $span';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicleId = car.vehicleId;
    if (vehicleId == null) return const SizedBox.shrink();

    final servicesAsync = ref.watch(vehicleServicesProvider(vehicleId));
    final services = servicesAsync.valueOrNull ?? const [];
    final documents = ref.watch(sharedDocumentsProvider(vehicleId)).valueOrNull ??
        const [];

    if (services.isEmpty && documents.isEmpty) return const SizedBox.shrink();

    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('היסטוריית טיפולים',
                  style: AppText.h3.copyWith(fontWeight: FontWeight.w800)),
            ),
            if (car.hasDocumentedHistory)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: AppSpace.xxs,
                ),
                decoration: BoxDecoration(
                  color: colors.tealLight,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  'תיק מתועד',
                  style: AppText.bodySm.copyWith(
                    color: colors.tealText,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        Text(
          _summary(services.length, car.historySpanMonths),
          style: context.text.bodyMuted,
        ),
        const SizedBox(height: AppSpace.md),

        if (receiptSummary(services) case final line?) ...[
          Text(line, style: context.text.caption),
          const SizedBox(height: AppSpace.sm),
        ],

        // Read-only: no onCorrect, so no way for a visitor to write into
        // someone else's history. The one thing a buyer can open is a
        // receipt the seller chose to show, in the copy they redacted.
        ServiceTimeline(
          records: services,
          onOpenSharedReceipt: (r) => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ReceiptViewerScreen(
                vehicleId: vehicleId,
                record: r,
                buyerCopy: true,
              ),
            ),
          ),
        ),

        if (documents.isNotEmpty) ...[
          const SizedBox(height: AppSpace.lg),
          const Text('מסמכים שהמוכר שיתף', style: AppText.subtitle),
          const SizedBox(height: AppSpace.md),
          DocumentList(
            vehicleId: vehicleId,
            documents: documents,
            readOnly: true,
          ),
          const SizedBox(height: AppSpace.sm),
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Text(
              'המסמכים הועלו על ידי המוכר ולא נבדקו על ידי BonnetCheck.',
              style: context.text.caption,
            ),
          ),
        ],
      ],
    );
  }
}

/// "2 מתוך 5 טיפולים עם תמונת חשבונית · המוכר בחר אילו להציג", or null when
/// the seller shows none.
///
/// The second half is not decoration. Counting only what was shown, without
/// saying it was chosen, would read as "the other three had no invoice" —
/// and the owner may simply have kept those private.
String? receiptSummary(List<ServiceRecord> services) {
  final shown = services.where((s) => s.buyerCanSeeReceipt).length;
  if (shown == 0) return null;
  return '$shown מתוך ${services.length} טיפולים עם תמונת חשבונית · '
      'המוכר בחר אילו להציג';
}
