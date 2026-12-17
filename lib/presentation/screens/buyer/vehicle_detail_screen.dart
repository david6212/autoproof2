import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/utils/document_redactor.dart';
import '../../../core/theme/app_text.dart';
import '../../../data/models/service_record.dart';
import '../../../data/models/vehicle.dart';
import '../../../data/models/vehicle_document.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/error_retry.dart';
import '../../widgets/document_list.dart';
import 'redact_document_screen.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/icon_tile.dart';
import '../../widgets/pick_photo.dart';
import '../../widgets/vehicle/documents_view.dart';
import '../../widgets/vehicle/service_history_view.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/receipt_viewer.dart';
import '../../widgets/vehicle/expenses_tab.dart';
import '../../widgets/vehicle/vehicle_overview.dart';
import 'add_service_screen.dart';

/// The passport itself — one car, everything known about it.
///
/// Tabs are added as the features that fill them land. A tab opening onto
/// "coming soon" is worse than a tab that is not there yet.
class VehicleDetailScreen extends ConsumerWidget {
  const VehicleDetailScreen({super.key, required this.vehicleId});

  final String vehicleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vehicleAsync = ref.watch(vehicleProvider(vehicleId));

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            vehicleAsync.valueOrNull?.nickname.trim().isNotEmpty == true
                ? vehicleAsync.value!.nickname.trim()
                : 'הרכב שלי',
          ),
          actions: [
            if (vehicleAsync.valueOrNull != null)
              _VehicleMenu(vehicle: vehicleAsync.value!),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'סקירה'),
              Tab(text: 'טיפולים'),
              Tab(text: 'הוצאות'),
              Tab(text: 'מסמכים'),
            ],
          ),
        ),
        body: SafeArea(
          child: vehicleAsync.when(
            loading: () => const _DetailSkeleton(),
            error: (_, __) => ErrorRetry(
              message: 'לא הצלחנו לטעון את הרכב',
              onRetry: () => ref.invalidate(vehicleProvider(vehicleId)),
            ),
            data: (vehicle) => vehicle == null
                ? const _Message('הרכב לא נמצא')
                : TabBarView(
                    children: [
                      VehicleOverview(vehicle: vehicle),
                      _ServicesTab(vehicle: vehicle),
                      ExpensesTab(vehicle: vehicle),
                      _DocumentsTab(vehicle: vehicle),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Removing a car from the garage.
///
/// Only possible while it holds no service records, which is the same rule the
/// security rules enforce. Rather than hiding the action once records exist,
/// it explains why: "delete and re-add" would otherwise be an eraser, and the
/// moment someone reaches for it is exactly the moment worth saying so.
class _VehicleMenu extends ConsumerWidget {
  const _VehicleMenu({required this.vehicle});

  final Vehicle vehicle;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    if (vehicle.serviceCount > 0) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('לא ניתן להסיר את הרכב'),
          content: Text(
            'לרכב יש ${vehicle.serviceCount == 1 ? 'רשומת טיפול אחת' : '${vehicle.serviceCount} רשומות טיפול'}, ורשומות טיפול לא '
            'נמחקות לעולם. אם אפשר היה להסיר רכב ולהוסיף אותו מחדש, זו הייתה '
            'דרך למחוק היסטוריה — וכל התיק היה מאבד את ערכו.\n\n'
            'אם מכרתם את הרכב, בחרו "מכרתי את הרכב" בתפריט.',
            style: AppText.body,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: const Text('הבנתי'),
            ),
          ],
        ),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('להסיר את הרכב?'),
        content: const Text(
          'הרכב יוסר מהרשימה שלכם. אין בו רשומות טיפול, אז לא הולך לאיבוד '
          'תיעוד.',
          style: AppText.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('ביטול'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('הסירו'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await ref.read(vehicleRepositoryProvider).deleteEmptyVehicle(vehicle.id);
      if (context.mounted) context.go('/garage');
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('לא הצלחנו להסיר את הרכב')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: 'עוד',
      onSelected: (value) {
        if (value == 'publish') {
          context.push('/vehicle/${vehicle.id}/publish');
        }
        if (value == 'sold') context.push('/vehicle/${vehicle.id}/sell');
        if (value == 'delete') _delete(context, ref);
      },
      itemBuilder: (_) => [
        if (!vehicle.isListed)
          const PopupMenuItem(value: 'publish', child: Text('פרסמו למכירה')),
        const PopupMenuItem(value: 'sold', child: Text('מכרתי את הרכב')),
        const PopupMenuItem(value: 'delete', child: Text('הסירו רכב')),
      ],
    );
  }
}

/// The history, and the one button that can change it.
class _ServicesTab extends ConsumerWidget {
  const _ServicesTab({required this.vehicle});

  final Vehicle vehicle;

  Future<void> _add(BuildContext context,
      {String? corrects, ServiceRecord? editing}) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddServiceScreen(
          vehicleId: vehicle.id,
          currentKm: vehicle.currentKm,
          correctsServiceId: corrects,
          editing: editing,
        ),
      ),
    );
  }

  /// Showing a receipt goes through the redaction screen every time — the
  /// owner can save it with nothing marked, but cannot get past seeing it.
  /// What lands at `file/shared` is only ever that screen's output; the
  /// original is read here and never written anywhere else.
  Future<void> _toggleReceiptShare(BuildContext context, WidgetRef ref,
      ServiceRecord record, bool share) async {
    final repo = ref.read(serviceRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (!share) {
      try {
        await repo.unshareReceipt(vehicleId: vehicle.id, serviceId: record.id);
      } catch (_) {
        messenger.showSnackBar(
            const SnackBar(content: Text('לא הצלחנו להסתיר את החשבונית')));
      }
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('להציג את החשבונית לקונים?'),
        content: const Text(
          'במסך הבא תסמנו מה להסתיר — שם, טלפון, כתובת. מה שלא תסמנו, כל מי '
          'שמחובר ויצפה במודעה יוכל לראות, כל עוד היא פעילה.\n\n'
          'המקור נשאר אצלכם. הסתרה מחדש מוחקת את העותק מיד; מה שאי אפשר '
          'לבטל הוא עותק שמישהו כבר שמר אצלו.',
          style: AppText.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('ביטול'),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('המשיכו לסימון'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    final original = await repo.receiptBytes(vehicle.id, record.id);
    if (!context.mounted) return;
    if (original == null) {
      messenger.showSnackBar(
          const SnackBar(content: Text('לא הצלחנו לפתוח את החשבונית')));
      return;
    }

    final redacted = await Navigator.of(context).push<RedactedDocument>(
      MaterialPageRoute(
        builder: (_) => RedactDocumentScreen(
            bytes: original, type: DocumentType.receipt),
      ),
    );
    if (redacted == null) return;

    try {
      await repo.shareReceipt(
        vehicleId: vehicle.id,
        serviceId: record.id,
        redacted: redacted,
      );
    } catch (_) {
      messenger.showSnackBar(
          const SnackBar(content: Text('לא הצלחנו לשתף את החשבונית')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(vehicleServicesProvider(vehicle.id));

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: const Text('הוסיפו טיפול'),
      ),
      body: servicesAsync.when(
        loading: () => const _DetailSkeleton(),
        error: (_, __) => ErrorRetry(
          compact: true,
          message: 'לא הצלחנו לטעון את הטיפולים',
          onRetry: () => ref.invalidate(vehicleServicesProvider(vehicle.id)),
        ),
        data: (records) => records.isEmpty
            ? _EmptyServices(onAdd: () => _add(context))
            : ServiceHistoryView(
                vehicle: vehicle,
                records: records,
                onOpenReceipt: (record) => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ReceiptViewerScreen(
                      vehicleId: vehicle.id,
                      record: record,
                    ),
                  ),
                ),
                // "הוסף תיקון" is gone from the row: since 25/08 the owner
                // edits the record itself. The correction path stays in the
                // model and the repository for the entries written while it
                // was the only way to fix one.
                onEdit: (r) => _add(context, editing: r),
                onToggleReceiptShare: (r, share) =>
                    _toggleReceiptShare(context, ref, r, share),
              ),
      ),
    );
  }
}

/// The filing cabinet.
class _DocumentsTab extends ConsumerStatefulWidget {
  const _DocumentsTab({required this.vehicle});

  final Vehicle vehicle;

  @override
  ConsumerState<_DocumentsTab> createState() => _DocumentsTabState();
}

class _DocumentsTabState extends ConsumerState<_DocumentsTab> {
  bool _uploading = false;

  Future<void> _add([DocumentType? chosen]) async {
    final type = chosen ?? await _askType();
    if (type == null || !mounted) return;

    final bytes = await pickPhoto(context, cameraLabel: 'צלמו את המסמך');
    if (bytes == null || !mounted) return;

    // Nothing reaches the repository without passing through here. The
    // redactor is what strips the EXIF block and burns in whatever the owner
    // painted over, and `DocumentActions.save` takes only its output — so
    // there is no path that stores an original by accident.
    final redacted = await Navigator.of(context).push<RedactedDocument>(
      MaterialPageRoute(
        builder: (_) => RedactDocumentScreen(bytes: bytes, type: type),
      ),
    );
    if (redacted == null || !mounted) return;

    // "Other" says nothing in a list, so that one is asked for a name. The
    // rest start as their kind and can be renamed.
    final name =
        type == DocumentType.other ? await askDocumentName(context) : null;
    if (!mounted) return;

    setState(() => _uploading = true);

    try {
      final id = await ref.read(documentActionsProvider).save(
            vehicleId: widget.vehicle.id,
            redacted: redacted,
            type: type,
            title: name ?? type.label,
          );
      _say(id == null
          ? 'לא הצלחנו לשמור את המסמך. נסו שוב'
          : 'המסמך נשמר, ורק אתם רואים אותו');
    } catch (_) {
      _say('לא הצלחנו לשמור את המסמך. נסו שוב');
    }
    if (mounted) setState(() => _uploading = false);
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  /// Runs a change and says so when it did not happen. An owner who turned a
  /// licence private has to know if it is still on show.
  Future<void> _try(Future<void> Function() change, String failed) async {
    try {
      await change();
    } catch (_) {
      _say(failed);
    }
  }

  Future<DocumentType?> _askType() => showModalBottomSheet<DocumentType>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: AppSpace.lg),
                const Text('איזה מסמך זה?', style: AppText.subtitle),
                const SizedBox(height: AppSpace.xs),
                Text('צילום או צילום מסך. קובץ PDF עדיין לא נתמך.',
                    style: context.text.caption),
                const SizedBox(height: AppSpace.sm),
                for (final t in DocumentType.values)
                  ListTile(
                    leading: IconTile(icon: documentIcon(t), size: 36),
                    title: Text(t.label),
                    subtitle: t.carriesPersonalData
                        ? const Text('כולל לרוב פרטים אישיים')
                        : null,
                    onTap: () => Navigator.of(c).pop(t),
                  ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final docsAsync = ref.watch(vehicleDocumentsProvider(widget.vehicle.id));
    final actions = ref.read(documentActionsProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      // No longer gated on Storage: a document's bytes go into Firestore, so
      // this is the one upload in the app that works without the Blaze plan.
      // Service receipts and listing photos still wait for a bucket.
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _uploading ? null : () => _add(),
        icon: _uploading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.upload_file),
        label: Text(_uploading ? 'שומר…' : 'העלו מסמך'),
      ),
      body: docsAsync.when(
        loading: () => const _DetailSkeleton(),
        error: (_, __) => ErrorRetry(
          compact: true,
          message: 'לא הצלחנו לטעון את המסמכים',
          onRetry: () =>
              ref.invalidate(vehicleDocumentsProvider(widget.vehicle.id)),
        ),
        data: (documents) => DocumentsView(
          vehicleId: widget.vehicle.id,
          isListed: widget.vehicle.isListed,
          documents: documents,
          onAdd: _uploading ? null : _add,
          onToggleShare: (doc, shared) => _try(
            () => actions.setShared(widget.vehicle.id, doc.id, shared),
            shared
                ? 'לא הצלחנו להציג את המסמך. הוא נשאר פרטי'
                : 'לא הצלחנו להסתיר את המסמך. הוא עדיין מסומן להצגה',
          ),
          onRename: (doc, title) => _try(
            () => actions.rename(widget.vehicle.id, doc.id, title),
            'לא הצלחנו לשנות את השם',
          ),
          onDelete: (doc) => _try(
            () => actions.remove(widget.vehicle.id, doc),
            'לא הצלחנו למחוק את המסמך',
          ),
        ),
      ),
    );
  }
}

class _EmptyServices extends StatelessWidget {
  const _EmptyServices({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HeroIcon(icon: Icons.build_outlined),
            const SizedBox(height: AppSpace.lg),
            const Text('עוד לא תועד כאן טיפול', style: AppText.h3),
            const SizedBox(height: AppSpace.sm),
            Text(
              'כל טיפול שתתעדו נשמר עם התאריך והקילומטראז\'. '
              'אחרי 3 רשומות לאורך חצי שנה הרכב יקבל תג "תיק מתועד", '
              'שיוצג לקונים אם תחליטו למכור.',
              textAlign: TextAlign.center,
              style: context.text.bodyMuted,
            ),
            const SizedBox(height: AppSpace.xl),
            PrimaryButton(label: 'הוסיפו טיפול ראשון', onPressed: onAdd),
          ],
        ),
      ),
    );
  }
}

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Skeleton(width: 180, height: 20),
            SizedBox(height: AppSpace.md),
            Skeleton(width: 120),
            SizedBox(height: AppSpace.xl),
            Skeleton(height: 70),
          ],
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Text(text, style: context.text.bodyMuted),
        ),
      );
}
