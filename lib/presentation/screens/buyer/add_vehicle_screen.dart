import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart' show popOrHome;
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/plate_formatter.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/gov_data_model.dart';
import '../../providers/vehicle_provider.dart';
import '../../widgets/error_note.dart';
import '../../widgets/form_section.dart';
import '../../widgets/garage/flow_parts.dart';
import '../../widgets/plate_field.dart';
import '../../widgets/plate_scan_button.dart';
import '../../widgets/primary_button_widget.dart';
import '../../widgets/spec_tile.dart';

/// Plate → official record → confirm → passport.
///
/// The plate is all we ask for. Everything else about the car comes from the
/// vehicle registry we already query for listings, so the owner is confirming
/// what the state says rather than typing out their own car.
class AddVehicleScreen extends ConsumerStatefulWidget {
  const AddVehicleScreen({super.key});

  @override
  ConsumerState<AddVehicleScreen> createState() => _AddVehicleScreenState();
}

class _AddVehicleScreenState extends ConsumerState<AddVehicleScreen> {
  final _plate = TextEditingController();
  final _nickname = TextEditingController();
  final _km = TextEditingController();
  bool _searching = false;
  String? _plateError;

  @override
  void dispose() {
    _plate.dispose();
    _nickname.dispose();
    _km.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    FocusScope.of(context).unfocus();
    final digits = PlateFormatter.digitsOnly(_plate.text);
    final error = Validators.plate(digits);
    setState(() => _plateError = error);
    if (error != null || _searching) return;

    setState(() => _searching = true);
    await ref.read(addVehicleControllerProvider.notifier).lookup(digits);

    // Return, do not merely skip the setState. Everything below touches a
    // TextEditingController and an auto-disposed provider, both of which are
    // gone once this screen is. Leaving the government lookup and walking back
    // is a normal thing to do — and the API call is slowest exactly when
    // somebody gives up on it, so this is the likely path, not the exotic one.
    if (!mounted) return;
    setState(() => _searching = false);

    // The registry's last-test reading is the best starting odometer we have,
    // and it saves the owner walking out to the car to read the dash.
    final testKm = ref.read(addVehicleControllerProvider).found?.testReading;
    if (testKm != null && _km.text.isEmpty) _km.text = '$testKm';
  }

  /// Back to the plate, with nothing of the rejected car left behind. The
  /// reading used to stay in the field, and the next car inherited it — into
  /// an odometer that only ever moves up.
  void _notMine() {
    _km.clear();
    _nickname.clear();
    ref.read(addVehicleControllerProvider.notifier).back();
  }

  Future<void> _save() async {
    final id = await ref.read(addVehicleControllerProvider.notifier).save(
          nickname: _nickname.text,
          currentKm: int.tryParse(_km.text) ?? 0,
        );
    if (!mounted || id == null) return;
    context.pushReplacement('/vehicle/$id');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(addVehicleControllerProvider);
    final found = state.found;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrHome(context)),
        title: const Text('הוספת רכב'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: [
            if (found == null) ..._plateStep(state) else ..._confirmStep(found),
          ],
        ),
      ),
    );
  }

  List<Widget> _plateStep(AddVehicleState state) {
    return [
      FlowPanel(
        title: 'מה מספר הרישוי?',
        body: 'נמשוך את פרטי הרכב ממשרד התחבורה כדי שלא תצטרכו להקליד אותם.',
        children: [
          PlateField(
            controller: _plate,
            errorText: _plateError,
            onSubmitted: (_) => _search(),
          ),
          const SizedBox(height: AppSpace.md),
          PrimaryButton(
            label: 'חפשו רכב',
            loading: _searching,
            onPressed: _search,
          ),
          if (PlateScanButton.supported && !_searching) ...[
            const SizedBox(height: AppSpace.sm),
            PlateScanButton(onPlate: (digits) {
              _plate.text = PlateFormatter.asTyped(digits);
              _search();
            }),
          ],
        ],
      ),
      if (state.error != null && !_searching) ...[
        const SizedBox(height: AppSpace.lg),
        ErrorNote(
          message: state.error!,
          action: state.alreadyOwned == null
              ? null
              : TextButton(
                  onPressed: () => context
                      .pushReplacement('/vehicle/${state.alreadyOwned!.id}'),
                  child: const Text('פתחו את הרכב'),
                ),
        ),
      ],
    ];
  }

  List<Widget> _confirmStep(GovData car) {
    final state = ref.watch(addVehicleControllerProvider);
    final saving = state.step == AddVehicleStep.saving;
    final name =
        car.commercialName.isNotEmpty ? car.commercialName : car.model;

    return [
      Text('זה הרכב שלכם?',
          style: AppText.h2.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: AppSpace.md),
      FlowCarHeader(
        title: '${car.make} $name',
        details: [if (car.year > 0) '${car.year}', car.trim],
      ),
      const SizedBox(height: AppSpace.md),
      SpecTileGrid(tiles: [
        if (car.fuelType.isNotEmpty)
          SpecTile(
            icon: Icons.local_gas_station_outlined,
            label: 'סוג דלק',
            value: car.fuelType,
          ),
        if (car.color.isNotEmpty)
          SpecTile(
            icon: Icons.palette_outlined,
            label: 'צבע',
            value: car.color,
          ),
        if (car.licenseExpiry != null)
          SpecTile(
            icon: Icons.event_available_outlined,
            label: 'תוקף טסט',
            value: car.licenseExpiryDisplay,
          ),
      ]),
      const SizedBox(height: AppSpace.lg),
      FormSection(
        icon: Icons.edit_outlined,
        title: 'כמה פרטים משלכם',
        children: [
          TextField(
            controller: _km,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(7),
            ],
            decoration: InputDecoration(
              labelText: 'קילומטראז\' נוכחי',
              // Said only when it happened. A car that never had a test came
              // up with an empty field and the same sentence under it.
              helperText: car.testReading == null
                  ? 'אפשר להשאיר ריק ולעדכן אחר כך'
                  : 'הושלם מהטסט האחרון — עדכנו אם הרכב נסע מאז',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          TextField(
            controller: _nickname,
            maxLength: 30,
            decoration: const InputDecoration(
              labelText: 'כינוי לרכב (לא חובה)',
              hintText: 'האוטו של אמא',
              counterText: '',
            ),
          ),
        ],
      ),
      if (state.error != null) ...[
        ErrorNote(message: state.error!),
        const SizedBox(height: AppSpace.lg),
      ],
      PrimaryButton(
        label: 'הוסיפו לרכבים שלי',
        loading: saving,
        onPressed: _save,
      ),
      const SizedBox(height: AppSpace.sm),
      TextButton(
        onPressed: saving ? null : _notMine,
        child: const Text('זה לא הרכב שלי'),
      ),
    ];
  }
}

extension on GovData {
  /// The last test's odometer. Zero is the dataset saying "never tested", not
  /// a reading.
  int? get testReading => (lastTestKm ?? 0) > 0 ? lastTestKm : null;
}
