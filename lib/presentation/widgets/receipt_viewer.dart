import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_text.dart';
import '../../data/models/service_record.dart';
import '../providers/vehicle_provider.dart';

/// One service receipt, fetched when it is opened and not before.
///
/// **The owner's screen only.** The bytes live in
/// `vehicles/{id}/services/{sid}/file/blob`, which the rules keep to the
/// owner — the record above it is readable to a buyer because a service
/// history is what a passport is for, while the invoice behind it carries a
/// name and often an address and is not.
///
/// Fetched lazily for the same reason the passport's documents are: the
/// timeline would otherwise download every invoice in it to draw a list.
class ReceiptViewerScreen extends ConsumerStatefulWidget {
  const ReceiptViewerScreen({
    super.key,
    required this.vehicleId,
    required this.record,
    this.buyerCopy = false,
  });

  final String vehicleId;
  final ServiceRecord record;

  /// A buyer opening a receipt the owner chose to show. Reads `file/shared`,
  /// the redacted copy, which is the only receipt file the rules give a
  /// buyer — never `file/blob`.
  final bool buyerCopy;

  /// What the caption under the picture says. Each sentence is a fact about
  /// what this file is; none says the invoice is genuine, because nothing
  /// here checked that.
  static String captionFor(ServiceRecord record, {required bool buyerCopy}) {
    if (buyerCopy) {
      return '${record.title} · תמונה שהמוכר צירף, אחרי שהסתיר בה פרטים. '
          'BonnetCheck לא אימתה אותה מול המוסך.';
    }
    return record.receiptShared
        ? '${record.title} · זה המקור, והוא נשאר אצלכם. לקונים מוצג העותק '
            'שבו הסתרתם פרטים, כל עוד המודעה פעילה.'
        : '${record.title} · הקבלה נשמרת בתיק שלכם בלבד ואינה מוצגת לקונים.';
  }

  @override
  ConsumerState<ReceiptViewerScreen> createState() =>
      _ReceiptViewerScreenState();
}

class _ReceiptViewerScreenState extends ConsumerState<ReceiptViewerScreen> {
  late Future<Uint8List?> _bytes;

  @override
  void initState() {
    super.initState();
    final repo = ref.read(serviceRepositoryProvider);
    _bytes = widget.buyerCopy
        ? repo.sharedReceiptBytes(widget.vehicleId, widget.record.id)
        : repo.receiptBytes(widget.vehicleId, widget.record.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.buyerCopy ? 'תמונת החשבונית' : 'קבלה')),
      body: SafeArea(
        child: FutureBuilder<Uint8List?>(
          future: _bytes,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final bytes = snap.data;
            if (bytes == null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.xxl),
                  child: Text(
                    'לא הצלחנו לפתוח את הקבלה.',
                    style: context.text.bodyMuted,
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return Column(
              children: [
                Expanded(
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Center(child: Image.memory(bytes)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpace.lg),
                  child: Text(
                    ReceiptViewerScreen.captionFor(widget.record,
                        buyerCopy: widget.buyerCopy),
                    style: context.text.micro,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
