import 'package:flutter/material.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/date_formatter.dart';
import '../../data/models/vehicle_document.dart';
import 'app_card.dart';
import 'document_viewer.dart';
import 'icon_tile.dart';

IconData documentIcon(DocumentType type) => switch (type) {
      DocumentType.licence => Icons.badge_outlined,
      DocumentType.insurance => Icons.shield_outlined,
      DocumentType.inspectionReport => Icons.fact_check_outlined,
      DocumentType.purchaseContract => Icons.handshake_outlined,
      DocumentType.receipt => Icons.receipt_long_outlined,
      DocumentType.other => Icons.description_outlined,
    };

/// Asks what to call a document. Null when the person backed out.
Future<String?> askDocumentName(BuildContext context, {String initial = ''}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(initial: initial),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('איך לקרוא למסמך?'),
        content: TextField(
          controller: _name,
          autofocus: true,
          maxLength: 60,
          onSubmitted: (_) => _done(),
          decoration: const InputDecoration(
            labelText: 'שם המסמך',
            hintText: 'ביטוח מקיף 2027',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('ביטול'),
          ),
          TextButton(onPressed: _done, child: const Text('שמרו')),
        ],
      );
}

/// The owner's attached files, each with its own sharing switch.
///
/// The switch is per document and not per vehicle because the documents are
/// not alike: an inspection report is exactly what a buyer should see, and a
/// vehicle licence has the owner's ID number and home address on it. One
/// global "share my documents" toggle would make the safe choice and the
/// useful choice the same choice, and people would pick useful.
class DocumentList extends StatelessWidget {
  const DocumentList({
    super.key,
    required this.vehicleId,
    required this.documents,
    this.onToggleShare,
    this.onDelete,
    this.onRename,
    this.readOnly = false,
  });

  /// Needed to fetch a file: the bytes live under the vehicle, not on the
  /// record, and there is no URL to follow.
  final String vehicleId;

  final List<VehicleDocument> documents;
  final void Function(VehicleDocument doc, bool shared)? onToggleShare;
  final void Function(VehicleDocument doc)? onDelete;

  final void Function(VehicleDocument doc, String title)? onRename;

  /// The buyer's view: open a document, nothing else.
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final d in documents)
          _DocumentRow(
            vehicleId: vehicleId,
            document: d,
            onToggleShare: readOnly ? null : onToggleShare,
            onDelete: readOnly ? null : onDelete,
            onRename: readOnly ? null : onRename,
          ),
      ],
    );
  }
}

class _DocumentRow extends StatelessWidget {
  const _DocumentRow({
    required this.vehicleId,
    required this.document,
    this.onToggleShare,
    this.onDelete,
    this.onRename,
  });

  final String vehicleId;

  final VehicleDocument document;
  final void Function(VehicleDocument doc, bool shared)? onToggleShare;
  final void Function(VehicleDocument doc)? onDelete;
  final void Function(VehicleDocument doc, String title)? onRename;

  void _open(BuildContext context) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DocumentViewerScreen(
            vehicleId: vehicleId,
            document: document,
          ),
        ),
      );

  Future<void> _rename(BuildContext context) async {
    final name =
        await askDocumentName(context, initial: document.displayTitle);
    if (name != null && name != document.displayTitle) {
      onRename?.call(document, name);
    }
  }

  /// What tells two licences apart: the kind when the name does not already
  /// say it, the day it went in, and how much of it was blacked out.
  String get _details => [
        if (document.displayTitle != document.type.label) document.type.label,
        'נשמר ב-${DateFormatter.format(document.uploadedAt)}',
        if (document.redactedAreas == 1)
          'אזור אחד הושחר'
        else if (document.redactedAreas > 1)
          '${document.redactedAreas} אזורים הושחרו',
      ].join(' · ');

  Future<void> _confirmShare(BuildContext context) async {
    // Only for the kinds that carry an ID number or an address. Warning on
    // every document would train people to tap through the warning.
    if (!document.type.carriesPersonalData) {
      onToggleShare?.call(document, true);
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('להציג את המסמך לקונים?'),
        content: Text(
          '${document.type.label} כולל לרוב פרטים אישיים — מספר תעודת זהות, '
          'כתובת או מספר פוליסה. כל מי שמחובר ויצפה במודעה יוכל לראות אותם, '
          'כל עוד המודעה פעילה.\n\n'
          'ביטול השיתוף מפסיק את הגישה מיד. מה שאי אפשר לבטל הוא עותק שמישהו '
          'כבר שמר אצלו.',
          style: AppText.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('ביטול'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('הציגו בכל זאת'),
          ),
        ],
      ),
    );
    if (ok == true) onToggleShare?.call(document, true);
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('למחוק את המסמך?'),
        content: const Text(
          'הקובץ יימחק לצמיתות ולא ניתן לשחזר אותו.',
          style: AppText.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('ביטול'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('מחקו'),
          ),
        ],
      ),
    );
    if (ok == true) onDelete?.call(document);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shared = document.isSharedWithBuyers;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => _open(context),
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Row(
                children: [
                  IconTile(icon: documentIcon(document.type), size: 40),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(document.displayTitle, style: AppText.subtitle),
                        Text(_details, style: context.text.caption),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.open_in_full, size: 18),
                        label: const Text('פתחו'),
                        onPressed: () => _open(context),
                      ),
                      if (onRename != null)
                        TextButton.icon(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('שנו שם'),
                          onPressed: () => _rename(context),
                        ),
                    ],
                  ),
                ),
                if (onDelete != null)
                  IconButton(
                    icon: Icon(Icons.delete_outline, color: colors.textMuted),
                    tooltip: 'מחקו',
                    onPressed: () => _confirmDelete(context),
                  ),
              ],
            ),
            if (onToggleShare != null) ...[
              Divider(height: AppSpace.lg, color: colors.cardBorder),
              Row(
                children: [
                  Icon(
                    shared ? Icons.visibility_outlined : Icons.lock_outline,
                    size: 18,
                    color: shared ? colors.tealText : colors.textMuted,
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      shared ? 'מוצג לקונים' : 'פרטי',
                      style: AppText.bodySm.copyWith(
                        color: shared ? colors.tealText : colors.textMuted,
                      ),
                    ),
                  ),
                  Switch(
                    value: shared,
                    onChanged: (v) => v
                        ? _confirmShare(context)
                        : onToggleShare!(document, false),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
