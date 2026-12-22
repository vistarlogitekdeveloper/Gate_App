import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../domain/stock_models.dart';

/// Reads piece labels one after another: the phone camera (any barcode or QR
/// code) and a box a scanner gun or the keyboard types into (Enter sends).
/// [onLabel] gets each label once, cleaned up (serialKey); the same label
/// seen again within a moment (the camera keeps seeing it) is ignored.
class LabelScanner extends StatefulWidget {
  const LabelScanner({super.key, required this.onLabel, this.busy = false});

  /// typed: from the box rather than the camera.
  final Future<void> Function(String label, {required bool typed}) onLabel;
  final bool busy;

  @override
  State<LabelScanner> createState() => _LabelScannerState();
}

class _LabelScannerState extends State<LabelScanner> {
  final _box = TextEditingController();
  final _focus = FocusNode();
  MobileScannerController? _camera;
  String? _last;
  DateTime _lastAt = DateTime(2000);
  bool _working = false;

  @override
  void initState() {
    super.initState();
    // Phones start with the camera; on a computer a scanner gun is likelier.
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
      _startCamera();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _startCamera() {
    _camera = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      facing: CameraFacing.back,
      returnImage: false,
      // Thin 1D labels (e.g. Code 128 "TK12LB260620015") need pixels: ask
      // for full HD (a laptop webcam otherwise opens at 640x480).
      cameraResolution: const Size(1920, 1080),
      // The kinds of codes piece labels use; fewer kinds = more tries a second.
      formats: const [
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.code93,
        BarcodeFormat.codabar,
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
        BarcodeFormat.itf14,
        BarcodeFormat.qrCode,
        BarcodeFormat.dataMatrix,
      ],
    );
  }

  @override
  void dispose() {
    _camera?.dispose();
    _box.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _take(String raw, {required bool typed}) async {
    final label = serialKey(raw);
    if (label.isEmpty || _working || widget.busy) return;
    final now = DateTime.now();
    if (!typed && label == _last && now.difference(_lastAt) < const Duration(seconds: 3)) return;
    _last = label;
    _lastAt = now;
    _working = true;
    try {
      await widget.onLabel(label, typed: typed);
    } finally {
      _working = false;
      if (mounted && typed) {
        _box.clear();
        _focus.requestFocus();
      }
    }
  }

  void _onDetect(BarcodeCapture capture) {
    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v != null && v.trim().isNotEmpty) {
        _take(v, typed: false);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cam = _camera;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cam != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 220,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(
                    controller: cam,
                    onDetect: _onDetect,
                    errorBuilder: (context, error) => Container(
                      color: Colors.black87,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Camera unavailable (${error.errorCode.name}). Allow the camera for this site, '
                        'or use a scanner gun / type the label below.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 260,
                      height: 110,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 2.5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 6,
                    top: 6,
                    child: IconButton.filledTonal(
                      tooltip: 'Close camera',
                      icon: const Icon(Icons.videocam_off_outlined),
                      onPressed: () => setState(() {
                        _camera?.dispose();
                        _camera = null;
                      }),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          OutlinedButton.icon(
            onPressed: () => setState(_startCamera),
            icon: const Icon(Icons.qr_code_scanner_outlined),
            label: const Text('Scan with camera'),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _box,
          focusNode: _focus,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [LengthLimitingTextInputFormatter(80)],
          decoration: InputDecoration(
            labelText: 'Label (scanner gun or type, then Enter)',
            hintText: 'e.g. TK12LB260620015',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.barcode_reader),
            suffixIcon: IconButton(
              tooltip: 'Add',
              icon: const Icon(Icons.keyboard_return_outlined),
              onPressed: () => _take(_box.text, typed: true),
            ),
          ),
          onSubmitted: (v) => _take(v, typed: true),
        ),
      ],
    );
  }
}

/// A short beep-like confirmation: a vibration on phones.
void labelFeedback({required bool ok}) {
  if (ok) {
    HapticFeedback.mediumImpact();
  } else {
    HapticFeedback.heavyImpact();
  }
}
