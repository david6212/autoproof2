import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../providers/cars_provider.dart';
import 'login_required_sheet.dart';
import 'report_sheet.dart';

/// Why someone is reporting a listing.
///
/// Fixed options rather than free text alone, so reports arrive sortable and
/// a reporter is nudged toward a fact about the listing. These mirror the
/// grounds set out in the content-removal policy.
enum ReportReason {
  misleading('פרטים שגויים או מטעים'),
  notForSale('הרכב אינו למכירה, או פורסם ללא רשות הבעלים'),
  fraud('חשד להונאה'),
  offensive('תוכן פוגעני או לא ראוי'),
  myDetails('המודעה כוללת פרטים שלי ללא הסכמתי'),
  duplicate('מודעה כפולה');

  const ReportReason(this.label);

  final String label;
}

/// What gets stored for a report: the reason, plus any detail the reporter
/// added. Kept out of the widget so the wording is testable.
String reportNote(ReportReason reason, String detail) =>
    reportText(reason.label, detail);

/// Reports a whole listing.
///
/// Goes to the same `data_corrections` collection as every other "this is
/// wrong" request, so there is one queue. Unlike a visitor
/// note, a report is never shown to anyone but the operator — and its own
/// author, by its id — which is why the free-text box here is freer than
/// note text.
Future<void> showReportListing(
  BuildContext context,
  WidgetRef ref, {
  required String carId,
}) async {
  if (ref.read(authStateProvider).valueOrNull == null) {
    showLoginRequired(context, action: 'לדווח על מודעה');
    return;
  }

  final sent = await showReportSheet(
    context,
    title: 'דיווח על המודעה',
    intro: 'הדיווח נשלח אלינו בלבד. הוא אינו מוצג למוכר ואינו מופיע במודעה.',
    reasons: [for (final r in ReportReason.values) r.label],
    onSend: (note) => ref.read(submitCorrectionProvider).call(
          kind: 'listing_report',
          carId: carId,
          note: note,
        ),
  );

  // null is a sheet closed without sending.
  if (sent == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(sent.filed
        ? 'הדיווח נשלח. נבדוק אותו ונטפל בהתאם.'
        : 'כבר דיווחתם על המודעה הזו, והדיווח ממתין לבדיקה.'),
  ));
}
