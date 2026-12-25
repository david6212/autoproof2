import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/utils/plate_reader.dart';

/// Points the camera at a number plate and returns the digits, or null.
///
/// Pushed straight onto the navigator rather than given a route: the answer
/// travels back as a value, so a plate never reaches an address.
///
/// **No picture is kept.** Live frames are read in memory and dropped. A
/// picture picked from the gallery is a copy the picker made; it is deleted as
/// soon as it has been read, and the original is untouched.
Future<String?> scanPlate(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const PlateScanScreen(),
      ),
    );

/// What the camera is doing, as far as the person holding the phone cares.
enum PlateScanState { starting, live, denied, unavailable }

class PlateScanScreen extends StatefulWidget {
  const PlateScanScreen({super.key});

  @override
  State<PlateScanScreen> createState() => _PlateScanScreenState();
}

class _PlateScanScreenState extends State<PlateScanScreen>
    with WidgetsBindingObserver {
  final _recogniser = TextRecognizer(script: TextRecognitionScript.latin);
  final _vote = PlateVote();

  CameraController? _camera;
  PlateScanState _state = PlateScanState.starting;
  String? _note;
  bool _opening = false;
  bool _reading = false;
  bool _done = false;
  bool _left = false;

  /// How many times the app was left, so a camera that finished opening after
  /// somebody had gone is not mistaken for one that is still wanted.
  int _leaves = 0;
  bool _picking = false;
  bool _torch = false;
  bool _close = false;
  double _maxZoom = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _done = true;
    final camera = _camera;
    _camera = null;
    camera?.dispose();
    _recogniser.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The camera belongs to whoever is on screen, so it is let go when the app
    // leaves it and taken back on return, the phone's settings included.
    //
    // Only after really leaving. The permission dialog also ends in `resumed`,
    // and opening again there asked a second time the moment somebody had said
    // no.
    if (state == AppLifecycleState.paused) {
      _left = true;
      _leaves++;
      _shut();
    } else if (state == AppLifecycleState.resumed && _left) {
      _left = false;
      if (_camera == null) _open();
    }
  }

  void _shut() {
    final camera = _camera;
    if (camera == null) return;
    _camera = null;
    camera.dispose();
    if (mounted) setState(() => _state = PlateScanState.starting);
  }

  Future<void> _open() async {
    if (_opening || _done) return;
    _opening = true;
    final leaves = _leaves;
    var stale = false;
    CameraController? camera;
    try {
      final all = await availableCameras();
      final back = all.where((c) => c.lensDirection == CameraLensDirection.back);
      if (all.isEmpty) throw CameraException('noCamera', null);
      camera = CameraController(
        back.isEmpty ? all.first : back.first,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await camera.initialize();
      final maxZoom = await camera.getMaxZoomLevel();
      if (!mounted || leaves != _leaves) {
        stale = true;
        await camera.dispose();
        return;
      }
      _vote.clear();
      await camera.startImageStream(_onFrame);
      if (!mounted || leaves != _leaves) {
        stale = true;
        await camera.dispose();
        return;
      }
      setState(() {
        _camera = camera;
        _maxZoom = maxZoom;
        _torch = false;
        _close = false;
        _state = PlateScanState.live;
      });
    } on CameraException catch (e) {
      await camera?.dispose();
      if (!mounted) return;
      setState(() => _state = e.code.startsWith('CameraAccess')
          ? PlateScanState.denied
          : PlateScanState.unavailable);
    } catch (_) {
      await camera?.dispose();
      if (mounted) setState(() => _state = PlateScanState.unavailable);
    } finally {
      _opening = false;
      // Left and already back while it was opening: `resumed` found it busy.
      if (stale && mounted && !_left) unawaited(_open());
    }
  }

  Future<void> _onFrame(CameraImage frame) async {
    final camera = _camera;
    // One frame at a time. The ones that arrive meanwhile are dropped, so a
    // slow phone reads fewer frames instead of falling behind.
    if (_reading || _picking || _done || camera == null) return;
    if (frame.planes.isEmpty) return;
    _reading = true;
    try {
      final turn = _turn(camera);
      final strip = PlateStrip.fromLuma(
        frame.planes.first.bytes,
        width: frame.width,
        height: frame.height,
        rowStride: frame.planes.first.bytesPerRow,
        quarterTurn: turn % 180 != 0,
      );
      if (strip == null) return;
      final read = await _recogniser.processImage(InputImage.fromBytes(
        bytes: strip.bytes,
        metadata: InputImageMetadata(
          size: Size(strip.width.toDouble(), strip.height.toDouble()),
          rotation: InputImageRotationValue.fromRawValue(turn) ??
              InputImageRotation.rotation0deg,
          format: InputImageFormat.nv21,
          bytesPerRow: strip.width,
        ),
      ));
      final upright = turn % 180 != 0
          ? Size(strip.height.toDouble(), strip.width.toDouble())
          : Size(strip.width.toDouble(), strip.height.toDouble());
      final plate = _vote.add(PlateReader.best(_lines(read, upright)));
      // Somebody who has just opened the gallery is no longer asking the
      // camera.
      if (plate != null && !_picking) _found(plate);
    } catch (_) {
      // A frame that would not read is followed by thirty more.
    } finally {
      _reading = false;
    }
  }

  /// How far the frame has to be turned to stand upright on this screen.
  int _turn(CameraController camera) {
    const held = {
      DeviceOrientation.portraitUp: 0,
      DeviceOrientation.landscapeLeft: 90,
      DeviceOrientation.portraitDown: 180,
      DeviceOrientation.landscapeRight: 270,
    };
    final device = held[camera.value.deviceOrientation] ?? 0;
    final sensor = camera.description.sensorOrientation;
    return camera.description.lensDirection == CameraLensDirection.front
        ? (sensor + device) % 360
        : (sensor - device + 360) % 360;
  }

  Iterable<ReadLine> _lines(RecognizedText read, Size size) sync* {
    final middle = size.center(Offset.zero);
    for (final block in read.blocks) {
      for (final line in block.lines) {
        yield ReadLine(
          line.text,
          height: line.boundingBox.height,
          offCentre: (line.boundingBox.center - middle).distance,
        );
      }
    }
  }

  void _found(String plate) {
    if (_done || !mounted) return;
    _done = true;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(plate);
  }

  Future<void> _fromGallery() async {
    if (_picking) return;
    _picking = true;
    _vote.clear();
    setState(() => _note = null);
    String? path;
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      path = picked?.path;
      if (path == null) return;
      final read = await _recogniser.processImage(InputImage.fromFilePath(path));
      var size = Size.zero;
      for (final b in read.blocks) {
        size = Size(
          size.width > b.boundingBox.right ? size.width : b.boundingBox.right,
          size.height > b.boundingBox.bottom
              ? size.height
              : b.boundingBox.bottom,
        );
      }
      final plate = PlateReader.best(_lines(read, size));
      if (plate != null) {
        _found(plate);
      } else if (mounted) {
        setState(() => _note = 'לא מצאנו מספר רישוי בתמונה. נסו תמונה קרובה '
            'וחדה יותר, או הקלידו את המספר.');
      }
    } catch (_) {
      if (mounted) setState(() => _note = 'לא הצלחנו לפתוח את התמונה.');
    } finally {
      _picking = false;
      if (path != null) {
        unawaited(File(path).delete().then((_) {}, onError: (_) {}));
      }
    }
  }

  Future<void> _toggleTorch() async {
    final camera = _camera;
    if (camera == null) return;
    try {
      await camera.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torch = !_torch);
    } on CameraException catch (_) {
      if (mounted) setState(() => _note = 'אין פנס במצלמה הזו.');
    }
  }

  Future<void> _toggleZoom() async {
    final camera = _camera;
    if (camera == null) return;
    final to = _close ? 1.0 : (_maxZoom < 2.5 ? _maxZoom : 2.5);
    try {
      await camera.setZoomLevel(to);
      if (mounted) setState(() => _close = !_close);
    } on CameraException catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final live = _state == PlateScanState.live && camera != null;
    return PlateScanView(
      state: _state,
      note: _note,
      preview: live ? _Cover(camera: camera) : null,
      torchOn: _torch,
      zoomedIn: _close,
      onTorch: live ? _toggleTorch : null,
      onZoom: live && _maxZoom > 1.2 ? _toggleZoom : null,
      onGallery: _fromGallery,
      onType: () => Navigator.of(context).pop(),
      onSettings: Geolocator.openAppSettings,
      onRetry: () {
        setState(() => _state = PlateScanState.starting);
        _open();
      },
    );
  }
}

/// The preview, filling the screen, cropped rather than stretched.
class _Cover extends StatelessWidget {
  const _Cover({required this.camera});

  final CameraController camera;

  @override
  Widget build(BuildContext context) {
    final size = camera.value.previewSize ?? const Size(1280, 720);
    final upright =
        MediaQuery.orientationOf(context) == Orientation.portrait;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: upright ? size.height : size.width,
          height: upright ? size.width : size.height,
          child: CameraPreview(camera),
        ),
      ),
    );
  }
}

/// Everything on the scanning screen except the camera itself, so it can be
/// drawn and tested without one.
class PlateScanView extends StatelessWidget {
  const PlateScanView({
    super.key,
    required this.state,
    this.note,
    this.preview,
    this.torchOn = false,
    this.zoomedIn = false,
    this.onTorch,
    this.onZoom,
    this.onGallery,
    this.onType,
    this.onSettings,
    this.onRetry,
  });

  final PlateScanState state;
  final String? note;
  final Widget? preview;
  final bool torchOn;
  final bool zoomedIn;
  final VoidCallback? onTorch;
  final VoidCallback? onZoom;
  final VoidCallback? onGallery;
  final VoidCallback? onType;
  final VoidCallback? onSettings;
  final VoidCallback? onRetry;

  /// What happens to the picture, said while the camera is on. The second
  /// sentence is there because the reading component is Google's and reports
  /// on itself; leaving it out would make the first one sound like the whole
  /// story.
  static const privacyLine =
      'התמונה נקראת בטלפון ולא נשמרת. רכיב הקריאה של Google שולח אליה נתונים '
      'טכניים על המכשיר ועל ביצועי הקריאה, לא את התמונה.';

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: p.brandDeep,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (preview != null) preview!,
            if (state == PlateScanState.live)
              CustomPaint(painter: _Window(p.plateYellow)),
            SafeArea(
              child: Theme(
                // White on dark, whatever the theme: the page is a camera.
                data: Theme.of(context).copyWith(
                  iconTheme: IconThemeData(color: p.onBrand),
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: p.onBrand),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpace.lg),
                    child: state == PlateScanState.live ||
                            state == PlateScanState.starting
                        ? _live(p)
                        : _stopped(p),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _top(AppPalette p) => Row(
        children: [
          _Round(icon: Icons.close, label: 'סגירה', onTap: onType),
          const Spacer(),
          if (onZoom != null) ...[
            _Round(
              icon: zoomedIn ? Icons.zoom_out : Icons.zoom_in,
              label: zoomedIn ? 'הרחקה' : 'קירוב',
              onTap: onZoom,
            ),
            const SizedBox(width: AppSpace.sm),
          ],
          if (onTorch != null)
            _Round(
              icon: torchOn ? Icons.flashlight_off : Icons.flashlight_on,
              label: torchOn ? 'כיבוי הפנס' : 'הדלקת הפנס',
              onTap: onTorch,
            ),
        ],
      );

  Widget _live(AppPalette p) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _top(p),
          const SizedBox(height: AppSpace.lg),
          Text(
            state == PlateScanState.starting
                ? 'פותחים את המצלמה…'
                : 'כוונו את הלוחית אל תוך המסגרת',
            textAlign: TextAlign.center,
            style: AppText.h2.copyWith(color: p.onBrand),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            'המספר ייקלט לבד, בלי לצלם.',
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: p.onBrand),
          ),
          const Spacer(),
          ..._ways(p),
          const SizedBox(height: AppSpace.md),
          Text(
            privacyLine,
            textAlign: TextAlign.center,
            style: AppText.bodySm.copyWith(color: p.onBrand, fontSize: 12.5),
          ),
        ],
      );

  Widget _stopped(AppPalette p) {
    final denied = state == PlateScanState.denied;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _top(p),
        const Spacer(),
        Icon(Icons.no_photography_outlined, size: 56, color: p.onBrand),
        const SizedBox(height: AppSpace.lg),
        Text(
          denied ? 'אין גישה למצלמה' : 'המצלמה לא נפתחה',
          textAlign: TextAlign.center,
          style: AppText.h2.copyWith(color: p.onBrand),
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          denied
              ? 'כדי לסרוק לוחית צריך לאשר לאפליקציה להשתמש במצלמה. אפשר גם '
                  'לבחור תמונה, או להקליד את המספר.'
              : 'ייתכן שאפליקציה אחרת משתמשת בה. אפשר לנסות שוב, לבחור '
                  'תמונה, או להקליד את המספר.',
          textAlign: TextAlign.center,
          style: AppText.body.copyWith(color: p.onBrand),
        ),
        const SizedBox(height: AppSpace.lg),
        _WhiteButton(
          label: denied ? 'פתחו את ההגדרות' : 'נסו שוב',
          onTap: denied ? onSettings : onRetry,
        ),
        const Spacer(),
        ..._ways(p),
      ],
    );
  }

  List<Widget> _ways(AppPalette p) => [
        if (note != null) ...[
          Container(
            padding: const EdgeInsets.all(AppSpace.md),
            decoration: BoxDecoration(
              color: p.brandDeep.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Text(
              note!,
              textAlign: TextAlign.center,
              style: AppText.body.copyWith(color: p.onBrand),
            ),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        Row(
          children: [
            Expanded(
              child: _LineButton(
                icon: Icons.photo_library_outlined,
                label: 'תמונה מהגלריה',
                onTap: onGallery,
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: _LineButton(
                icon: Icons.keyboard_outlined,
                label: 'הקלדת המספר',
                onTap: onType,
              ),
            ),
          ],
        ),
      ];
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: label,
        onPressed: onTap,
        style: IconButton.styleFrom(
          fixedSize: const Size(48, 48),
          backgroundColor: context.colors.brandDeep.withValues(alpha: 0.72),
          foregroundColor: context.colors.onBrand,
        ),
        icon: Icon(icon),
      );
}

class _WhiteButton extends StatelessWidget {
  const _WhiteButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ElevatedButton(
        onPressed: onTap,
        style: (Theme.of(context).elevatedButtonTheme.style ??
                const ButtonStyle())
            .copyWith(
          backgroundColor: WidgetStatePropertyAll(context.colors.onBrand),
          foregroundColor: WidgetStatePropertyAll(context.colors.brandDeep),
        ),
        child: Text(label),
      );
}

class _LineButton extends StatelessWidget {
  const _LineButton(
      {required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
        backgroundColor: p.brandDeep.withValues(alpha: 0.72),
        foregroundColor: p.onBrand,
        side: BorderSide(color: p.onBrand.withValues(alpha: 0.6)),
      ),
      icon: Icon(icon, size: 19),
      label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
    );
  }
}

/// Darkens everything but a plate-shaped window in the middle.
class _Window extends CustomPainter {
  const _Window(this.edge);

  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final width = (size.width - 48).clamp(0.0, 420.0);
    final hole = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: size.center(Offset.zero), width: width, height: width * 0.36),
      const Radius.circular(18),
    );
    canvas.drawPath(
      Path.combine(PathOperation.difference,
          Path()..addRect(Offset.zero & size), Path()..addRRect(hole)),
      Paint()..color = const Color(0x99000000),
    );
    canvas.drawRRect(
      hole,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_Window old) => old.edge != edge;
}
