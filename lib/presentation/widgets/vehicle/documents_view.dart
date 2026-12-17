import 'package:flutter/material.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../data/models/vehicle_document.dart';
import '../app_card.dart';
import '../document_list.dart';
import '../icon_tile.dart';

/// The owner's filing cabinet: who can see what, the kinds that are not in it
/// yet, and the documents themselves.
class DocumentsView extends StatelessWidget {
  const DocumentsView({
    super.key,
    required this.vehicleId,
    required this.isListed,
    required this.documents,
    required this.onAdd,
    required this.onToggleShare,
    required this.onRename,
    required this.onDelete,
  });

  final String vehicleId;
  final bool isListed;
  final List<VehicleDocument> documents;

  /// Null while one is being saved.
  final void Function(DocumentType type)? onAdd;
  final void Function(VehicleDocument doc, bool shared) onToggleShare;
  final void Function(VehicleDocument doc, String title) onRename;
  final void Function(VehicleDocument doc) onDelete;

  /// The ones nearly every car has. Receipts belong on the service they are
  /// for, and "other" is not something to suggest.
  static const _usual = [
    DocumentType.licence,
    DocumentType.insurance,
    DocumentType.inspectionReport,
    DocumentType.purchaseContract,
  ];

  /// Who can see the documents right now. "Shown to buyers" on a car that is
  /// not for sale is a choice for later, and reading it as "strangers are
  /// looking at my licence" would be wrong.
  static String visibility(List<VehicleDocument> docs, {required bool listed}) {
    final shared = docs.where((d) => d.isSharedWithBuyers).length;
    if (shared == 0) return 'רק אתם רואים את המסמכים';
    if (!listed) {
      return shared == 1
          ? 'הרכב לא מפורסם, ולכן אף קונה לא רואה עכשיו את המסמך שבחרתם להציג'
          : 'הרכב לא מפורסם, ולכן אף קונה לא רואה עכשיו את $shared המסמכים '
              'שבחרתם להציג';
    }
    return shared == 1
        ? 'מסמך אחד מוצג עכשיו לקונים'
        : '$shared מסמכים מוצגים עכשיו לקונים';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final open = isListed && documents.any((d) => d.isSharedWithBuyers);
    final missing = [
      for (final t in _usual)
        if (!documents.any((d) => d.type == t)) t,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        96, // clears the floating button
      ),
      children: [
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(
                  icon: open ? Icons.visibility_outlined : Icons.lock_outline,
                  size: 40),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(visibility(documents, listed: isListed),
                        style: AppText.subtitle),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      'כל מסמך נשמר פרטי, ולכל אחד בנפרד תבחרו אם להציג אותו '
                      'לקונים כשהרכב מפורסם. לפני השמירה תוכלו להשחיר פרטים, '
                      'ונתוני המיקום של הצילום מוסרים תמיד.',
                      style: context.text.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        DocumentList(
          vehicleId: vehicleId,
          documents: documents,
          onToggleShare: onToggleShare,
          onRename: onRename,
          onDelete: onDelete,
        ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            documents.isEmpty ? 'מה כדאי לשמור כאן' : 'אפשר להוסיף גם',
            style: AppText.subtitle,
          ),
          const SizedBox(height: AppSpace.sm),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
            child: Column(
              children: [
                for (final t in missing)
                  ListTile(
                    enabled: onAdd != null,
                    leading: IconTile(icon: documentIcon(t), size: 36),
                    title: Text(t.label, style: AppText.body),
                    trailing: Icon(Icons.add, color: colors.tealText2),
                    onTap: onAdd == null ? null : () => onAdd!(t),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
