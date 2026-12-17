import 'package:flutter/material.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../core/utils/money_formatter.dart';
import '../../../data/models/car_cost.dart';
import '../../../data/models/service_record.dart';
import '../../../data/models/vehicle.dart';
import '../documented_progress_meter.dart';
import '../service_timeline.dart';
import '../spec_tile.dart';

/// The owner's services tab: when the car was last in, what it cost so far,
/// how the file is doing, and then the history itself.
class ServiceHistoryView extends StatefulWidget {
  const ServiceHistoryView({
    super.key,
    required this.vehicle,
    required this.records,
    required this.onEdit,
    required this.onOpenReceipt,
    required this.onToggleReceiptShare,
  });

  final Vehicle vehicle;

  /// Newest first, as the repository hands them over. Never empty.
  final List<ServiceRecord> records;
  final void Function(ServiceRecord record) onEdit;
  final void Function(ServiceRecord record) onOpenReceipt;
  final void Function(ServiceRecord record, bool share) onToggleReceiptShare;

  /// Below this many records the list is short enough to just read.
  static const filterFrom = 5;

  @override
  State<ServiceHistoryView> createState() => _ServiceHistoryViewState();
}

class _ServiceHistoryViewState extends State<ServiceHistoryView> {
  ServiceType? _type;

  @override
  Widget build(BuildContext context) {
    final records = widget.records;
    final types = [
      for (final t in ServiceType.values)
        if (records.any((r) => r.type == t)) t,
    ];
    final showFilter =
        records.length >= ServiceHistoryView.filterFrom && types.length > 1;
    // An edit can take the last record of the chosen kind with it.
    final type = showFilter && types.contains(_type) ? _type : null;
    final spent = CarCost.total(CarCost.all(const [], records));

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        96, // clears the floating button
      ),
      children: [
        SpecTileGrid(tiles: [
          SpecTile(
            icon: Icons.event_available_outlined,
            label: 'רשומה אחרונה',
            value: DateFormatter.format(records.first.date),
          ),
          SpecTile(
            icon: Icons.payments_outlined,
            label: 'עלות שתועדה',
            value: spent > 0 ? MoneyFormatter.format(spent) : 'לא נרשמה',
          ),
        ]),
        const SizedBox(height: AppSpace.lg),
        DocumentedProgressMeter(progress: widget.vehicle.documentedProgress),
        if (showFilter)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.lg),
            child: Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              children: [
                ChoiceChip(
                  label: const Text('הכול'),
                  selected: type == null,
                  onSelected: (_) => setState(() => _type = null),
                ),
                for (final t in types)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: type == t,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
          )
        else
          const SizedBox.shrink(),
        ServiceTimeline(
          records: records,
          only: type,
          // Owner only: the bytes sit behind a rule that names the owner, so
          // this callback is what a buyer's copy of the widget does not get.
          onOpenReceipt: widget.onOpenReceipt,
          onEdit: widget.onEdit,
          onToggleReceiptShare: widget.onToggleReceiptShare,
        ),
      ],
    );
  }
}
