import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../data/models/ownership_transfer.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/error_note.dart';
import '../../widgets/garage/flow_parts.dart';
import '../../widgets/plate_text.dart';
import '../../widgets/primary_button_widget.dart';

/// The buyer's end of the handover: type the code, inherit the history.
///
/// The code is the only secret in the flow — transfers can be fetched by id
/// and never listed — so this screen is the one place it is used, and a wrong
/// code simply finds nothing.
class ClaimVehicleScreen extends ConsumerStatefulWidget {
  const ClaimVehicleScreen({super.key});

  @override
  ConsumerState<ClaimVehicleScreen> createState() => _ClaimVehicleScreenState();
}

class _ClaimVehicleScreenState extends ConsumerState<ClaimVehicleScreen> {
  final _code = TextEditingController();
  OwnershipTransfer? _found;
  String? _error;
  bool _working = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    FocusScope.of(context).unfocus();
    if (OwnershipTransfer.normaliseCode(_code.text).length !=
        OwnershipTransfer.codeLength) {
      setState(() => _error = 'הקוד הוא ${OwnershipTransfer.codeLength} תווים');
      return;
    }
    setState(() {
      _working = true;
      _error = null;
    });

    try {
      final transfer = await ref.read(transferActionsProvider).lookup(_code.text);
      if (!mounted) return;
      if (transfer == null) {
        setState(() => _error = 'לא מצאנו קוד כזה. בדקו שוב מול המוכר');
      } else if (!transfer.isClaimable) {
        setState(() => _error = 'הקוד כבר נוצל או שפג תוקפו');
      } else {
        setState(() => _found = transfer);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'לא הצלחנו לבדוק את הקוד. נסו שוב');
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _claim() async {
    final transfer = _found;
    if (transfer == null) return;

    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await ref.read(transferActionsProvider).claim(transfer);
      if (mounted) context.pushReplacement('/vehicle/${transfer.vehicleId}');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = e is StateError
            ? e.message
            : 'לא הצלחנו להשלים את ההעברה. בקשו מהמוכר קוד חדש';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('קניתי רכב דרך BonnetCheck'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: _found == null ? _codeStep() : _confirmStep(_found!),
        ),
      ),
    );
  }

  List<Widget> _codeStep() => [
        FlowPanel(
          title: 'הזינו את קוד המסירה',
          body: 'המוכר מקבל אותו באפליקציה כשהוא מסמן שהרכב נמכר. '
              '${OwnershipTransfer.codeLength} תווים, אותיות ומספרים.',
          children: [
            Directionality(
              // The code is Latin. In an RTL field it would render reversed as
              // it is typed, and people correct what they see rather than what
              // is stored.
              textDirection: TextDirection.ltr,
              child: TextField(
                controller: _code,
                textAlign: TextAlign.center,
                textCapitalization: TextCapitalization.characters,
                maxLength: OwnershipTransfer.codeLength,
                autocorrect: false,
                enableSuggestions: false,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')),
                  _UpperCaseFormatter(),
                ],
                style: AppText.display.copyWith(
                  fontSize: 30,
                  letterSpacing: 10,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                decoration: const InputDecoration(
                  hintText: '······',
                  counterText: '',
                ),
                onSubmitted: (_) => _lookup(),
              ),
            ),
            const SizedBox(height: AppSpace.md),
            PrimaryButton(
              label: 'בדקו קוד',
              loading: _working,
              onPressed: _lookup,
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpace.lg),
          ErrorNote(message: _error!),
        ],
      ];

  List<Widget> _confirmStep(OwnershipTransfer transfer) {
    final services = transfer.servicesCarried;
    return [
      Text('זה הרכב שקניתם?',
          style: AppText.h2.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: AppSpace.md),
      FlowCarHeader(
        title: transfer.vehicleTitle.isEmpty ? 'רכב' : transfer.vehicleTitle,
        footer: PlateText(
          transfer.plate,
          style: AppText.bodySm.copyWith(color: context.colors.onBrand),
        ),
      ),
      const SizedBox(height: AppSpace.lg),
      FlowFact(
        icon: Icons.history,
        text: services == 0
            ? 'לרכב אין רשומות טיפול מתועדות'
            : services == 1
                ? 'רשומת טיפול אחת תעבור אליכם'
                : '$services רשומות טיפול יעברו אליכם',
      ),
      // Not "could not be changed" — an owner may correct a record since
      // 25/08. What holds is that none can be deleted and every correction
      // carries its date on the timeline.
      const FlowFact(
        icon: Icons.edit_note_outlined,
        text: 'הרשומות נכתבו על ידי הבעלים הקודם. אי אפשר היה למחוק אותן, '
            'ורשומה שתוקנה מסומנת בתאריך התיקון.',
      ),
      const FlowFact(
        icon: Icons.lock_outline,
        text: 'המסמכים, ההוצאות וצילומי החשבוניות של הבעלים הקודם לא עוברים.',
      ),
      if (_error != null) ...[
        const SizedBox(height: AppSpace.md),
        ErrorNote(message: _error!),
      ],
      const SizedBox(height: AppSpace.xl),
      PrimaryButton(
        label: 'קבלו את הרכב',
        loading: _working,
        onPressed: _claim,
      ),
      const SizedBox(height: AppSpace.sm),
      TextButton(
        onPressed: _working ? null : () => setState(() => _found = null),
        child: const Text('זה לא הרכב שלי'),
      ),
    ];
  }
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) =>
      TextEditingValue(
        text: newValue.text.toUpperCase(),
        selection: newValue.selection,
      );
}
