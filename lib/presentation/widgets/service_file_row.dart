import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/models/car_model.dart';
import '../providers/vehicle_provider.dart';
import 'action_row.dart';

/// Opens — creating it first if need be — the passport behind this listing.
///
/// A seller who published the ordinary way has no passport, so the first tap
/// makes one for this plate and attaches it. The second tap onward just opens
/// it. Either way they land on the services tab of a real, append-only
/// history rather than a free-text box that would carry no weight with a buyer.
class ServiceFileRow extends ConsumerStatefulWidget {
  const ServiceFileRow({super.key, required this.car, this.detail});

  final CarModel car;
  final String? detail;

  @override
  ConsumerState<ServiceFileRow> createState() => _ServiceFileRowState();
}

class _ServiceFileRowState extends ConsumerState<ServiceFileRow> {
  bool _working = false;

  Future<void> _open() async {
    setState(() => _working = true);
    String? vehicleId;
    try {
      vehicleId = await ref.read(documentListingProvider)(widget.car);
    } catch (_) {
      // Same message as "none": either way there is nothing to open, and the
      // spinner must not turn forever.
    }
    if (!mounted) return;
    setState(() => _working = false);
    if (vehicleId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('לא הצלחנו לפתוח את תיק הרכב')),
      );
      return;
    }
    context.push('/vehicle/$vehicleId');
  }

  @override
  Widget build(BuildContext context) {
    final documented = widget.car.serviceCount > 0;
    return ActionRow(
      icon: Icons.build_outlined,
      label:
          documented
              ? 'תיק הטיפולים (${widget.car.serviceCount})'
              : 'תעדו את הטיפולים שעשיתם',
      detail: widget.detail,
      busy: _working,
      onTap: _working ? null : _open,
    );
  }
}
