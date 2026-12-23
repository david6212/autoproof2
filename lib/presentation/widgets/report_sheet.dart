import 'package:flutter/material.dart';

import '../../core/theme/app_dimens.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_text.dart';

/// What gets stored for a report: the reason, plus any detail the reporter
/// added. Kept out of the widget so the wording is testable.
String reportText(String reason, String detail) {
  final trimmed = detail.trim();
  return trimmed.isEmpty ? reason : '$reason — $trimmed';
}

/// How a report ended: [filed] is false when an earlier one is still open.
typedef ReportOutcome = ({bool filed, bool alsoBlock});

/// Asks why, and sends it. Null when closed without sending.
///
/// Shared by the listing report and the chat report, so both ask the same
/// way: a closed list first, free text second.
Future<ReportOutcome?> showReportSheet(
  BuildContext context, {
  required String title,
  required String intro,
  required List<String> reasons,
  required Future<bool> Function(String note) onSend,
  bool offerBlock = false,
}) {
  return showModalBottomSheet<ReportOutcome>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder:
        (_) => _ReportSheet(
          title: title,
          intro: intro,
          reasons: reasons,
          onSend: onSend,
          offerBlock: offerBlock,
        ),
  );
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({
    required this.title,
    required this.intro,
    required this.reasons,
    required this.onSend,
    required this.offerBlock,
  });

  final String title;
  final String intro;
  final List<String> reasons;
  final Future<bool> Function(String note) onSend;
  final bool offerBlock;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String? _reason;
  final _detail = TextEditingController();
  bool _alsoBlock = false;
  bool _sending = false;
  bool _failed = false;

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) return;
    setState(() {
      _sending = true;
      _failed = false;
    });
    try {
      final filed = await widget.onSend(reportText(reason, _detail.text));
      if (mounted) {
        Navigator.pop(context, (filed: filed, alsoBlock: _alsoBlock));
      }
    } catch (_) {
      // Stays open with everything that was typed. The button used to spin
      // for good, which reads as "sending" and never was.
      if (mounted) {
        setState(() {
          _sending = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Scrolls: seven reasons, a text box and a keyboard do not fit a phone.
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        left: AppSpace.lg,
        right: AppSpace.lg,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpace.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: AppText.h3),
          const SizedBox(height: AppSpace.xs),
          Text(widget.intro, style: context.text.caption),
          const SizedBox(height: AppSpace.lg),
          for (final r in widget.reasons)
            RadioListTile<String>(
              value: r,
              groupValue: _reason,
              onChanged: _sending ? null : (v) => setState(() => _reason = v),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(r, style: AppText.bodySm),
            ),
          const SizedBox(height: AppSpace.sm),
          TextField(
            controller: _detail,
            enabled: !_sending,
            maxLines: 3,
            maxLength: 400,
            decoration: const InputDecoration(
              labelText: 'פרטים נוספים (לא חובה)',
              alignLabelWithHint: true,
            ),
          ),
          if (widget.offerBlock)
            CheckboxListTile(
              value: _alsoBlock,
              onChanged:
                  _sending
                      ? null
                      : (v) => setState(() => _alsoBlock = v ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('לחסום גם', style: AppText.bodySm),
              subtitle: Text(
                'שניכם לא תוכלו לשלוח הודעות זה לזה.',
                style: context.text.micro,
              ),
            ),
          if (_failed) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              'הדיווח לא נשלח. נסו שוב.',
              style: AppText.bodySm.copyWith(color: context.colors.errorRed),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _reason == null || _sending ? null : _send,
              child:
                  _sending
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Text('שלחו דיווח'),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
      ),
    );
  }
}
