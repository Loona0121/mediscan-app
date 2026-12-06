import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'result_screen.dart';
import '../services/gemini_service.dart';

// ─── Result model ─────────────────────────────────────────────────────────────

class ScanResult {
  final String rawText;
  final String? productName;
  final String? expiryDate;
  final String? imagePath; // back/expiry-side photo
  final String? frontImagePath; // front-label photo
  final bool usedGeminiFallback;

  final Future<Map<String, dynamic>>? geminiFuture;

  /// Scanned product barcode (null if the user skipped the barcode step).
  final String? barcode;

  /// Row from the `products` table when the barcode was already known.
  final Map<String, dynamic>? knownProduct;

  const ScanResult({
    required this.rawText,
    this.productName,
    this.expiryDate,
    this.imagePath,
    this.frontImagePath,
    this.usedGeminiFallback = false,
    this.geminiFuture,
    this.barcode,
    this.knownProduct,
  });
}

// ─── Expiry-date regex helper ─────────────────────────────────────────────────

class ExpiryExtractor {
  static const Map<String, String> _monthNames = {
    'jan': '01',
    'feb': '02',
    'mar': '03',
    'apr': '04',
    'may': '05',
    'jun': '06',
    'jul': '07',
    'aug': '08',
    'sep': '09',
    'oct': '10',
    'nov': '11',
    'dec': '12',
  };

  static final List<RegExp> _labeledPatterns = [
    RegExp(
      r'EXP(?:IRY|IRES)?[:\s.]+(?:[A-Z][:.\s]+)?([A-Z]{3})[.\s/\\-]+(20[2-9]\d)',
      caseSensitive: false,
    ),
    RegExp(
      r'EXP(?:IRY|IRES)?[:\s.]+(?:[A-Z][:.\s]+)?(\d{1,2})[/\\\-.\s]+(20[2-9]\d)',
      caseSensitive: false,
    ),
    RegExp(
      r'(?:USE\s+BEFORE|BEST\s+BEFORE)[:\s.]+(\d{1,2})[/\\\-]+(20[2-9]\d)',
      caseSensitive: false,
    ),
    RegExp(
      r'BB[:\s.]+(\d{1,2})[/\\\-]+(20[2-9]\d)',
      caseSensitive: false,
    ),
    RegExp(
      r'\bE[:\s]+([A-Z]{3})[.\s/\\\-]+(20[2-9]\d)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\bE[:\s]+(\d{1,2})[/\\\-.\s]+(20[2-9]\d)\b',
      caseSensitive: false,
    ),
  ];

  static final List<RegExp> _bareDatePatterns = [
    RegExp(
      r'\b(20[2-9]\d)[/\\\-](0[1-9]|1[0-2])\b',
    ),
    RegExp(
      r'\b(0[1-9]|1[0-2])[/\\\-](20[2-9]\d)\b',
    ),
    RegExp(
      r'\b(0[1-9]|1[0-2])\s(20[2-9]\d)\b',
    ),
    RegExp(
      r'\b(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)[/\s\\\-.]+(20[2-9]\d)\b',
      caseSensitive: false,
    ),
  ];

  static String? extract(String text) {
    final cleanedLines = text
        .split('\n')
        .where((line) {
          final lower = line.toLowerCase().trim();

          if (lower.contains('mfg') ||
              lower.contains('mfd') ||
              lower.contains('manufactured') ||
              lower.contains('manufacture date') ||
              lower.contains('prod.date') ||
              lower.contains('production date')) {
            return false;
          }

          if (RegExp(
            r'^M[:\s]+[A-Za-z]{3}[.\s/\\\-]+20\d{2}',
            caseSensitive: false,
          ).hasMatch(lower)) {
            return false;
          }

          return true;
        })
        .join('\n');

    for (final re in _labeledPatterns) {
      final match = re.firstMatch(cleanedLines);
      if (match == null) continue;

      final group1 = match.group(1)!.toLowerCase().trim();

      if (_monthNames.containsKey(group1)) {
        final month = _monthNames[group1]!;
        final year = match.group(2)!.trim();
        return '$year-$month';
      }

      final rawMonth = group1.replaceAll(' ', '').padLeft(2, '0');
      final rawYear = match.group(2)!.replaceAll(' ', '');
      final parsedMonth = int.tryParse(rawMonth);

      if (parsedMonth != null && parsedMonth >= 1 && parsedMonth <= 12) {
        return '$rawYear-$rawMonth';
      }
    }

    // Labeled date with a 2-digit year, e.g. "EXP 03/28" -> 2028-03
    final twoDigitYear = RegExp(
      r'EXP(?:IRY|IRES)?[:\s.]+(\d{1,2})[/\\\-.\s]+(2[5-9]|3\d)\b',
      caseSensitive: false,
    ).firstMatch(cleanedLines);
    if (twoDigitYear != null) {
      final m = int.tryParse(twoDigitYear.group(1)!);
      if (m != null && m >= 1 && m <= 12) {
        return '20${twoDigitYear.group(2)}-${m.toString().padLeft(2, '0')}';
      }
    }

    for (final re in _bareDatePatterns) {
      final match = re.firstMatch(cleanedLines);
      if (match == null) continue;

      if (re.pattern.startsWith(r'\b(20')) {
        final year = match.group(1)!.trim();
        final month = match.group(2)!.replaceAll(' ', '').padLeft(2, '0');
        return '$year-$month';
      }

      final group1 = match.group(1)!.toLowerCase().trim();

      if (_monthNames.containsKey(group1)) {
        final month = _monthNames[group1]!;
        final year = match.group(2)!.trim();
        return '$year-$month';
      }

      final rawMonth = group1.replaceAll(' ', '').padLeft(2, '0');
      final rawYear = match.group(2)!.replaceAll(' ', '');
      final parsedMonth = int.tryParse(rawMonth);

      if (parsedMonth == null || parsedMonth < 1 || parsedMonth > 12) {
        continue;
      }

      return '$rawYear-$rawMonth';
    }

    return null;
  }
}

// ─── ScanScreen ───────────────────────────────────────────────────────────────

class ScanScreen extends StatefulWidget {
  /// Barcode read by BarcodeScanScreen (null if skipped).
  final String? barcode;

  /// Known product for that barcode. When set, the front-of-pack capture
  /// is skipped and we go straight to the expiry / lot side.
  final Map<String, dynamic>? knownProduct;

  const ScanScreen({super.key, this.barcode, this.knownProduct});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  CameraController? _cameraController;
  late TextRecognizer _textRecognizer;

  bool _isProcessing = false;
  bool _isCameraInitialized = false;
  bool _hasNavigated = false;
  bool _isNavigating = false;

  int _scanStage = 1;
  // Gate for Stage 2 — brief pause after flipping so the camera can
  // refocus before OCR starts trying to trigger a capture.
  bool _stage2Ready = false;

  String _stage1Text = '';
  String? _frontImagePath;

  // FRONT Gemini call, started as soon as the front photo is taken so it
  // runs in the background while the user flips the product.
  Future<Map<String, dynamic>>? _frontGeminiFuture;
  bool _isTorchOn = false;

  // When Stage 2 became ready. If no readable expiry date is detected within
  // _stage2Timeout, we auto-capture anyway and let Gemini read the photo.
  DateTime? _stage2ReadyAt;
  static const Duration _stage2Timeout = Duration(seconds: 5);

  // The expiry date must be read in this many frames IN A ROW before the
  // photo is taken, so a random glimpse of text does not trigger it.
  static const int _hitsNeeded = 2;
  int _expiryHits = 0;
  String? _expiryCandidate; // the date being confirmed
  int _expiryMisses = 0; // frames in a row where no date was read

  // After _stage2Timeout without a readable date we do NOT capture by
  // ourselves any more; we show a "Take photo" button instead.
  bool _showManualCapture = false;
  String _lastBackText = '';

  String _statusMessage = 'Point the camera at the FRONT of the medicine';
  int _frameCount = 0;

  bool _showInstructions = false;

  // Fewer frames processed per second on the front side; each one that
  // clears the length bar is enough (no multi-frame stability wait).
  static const int _frameSkip = 5;

  // The expiry/lot side is harder to read (tiny, dot-matrix, curved), so
  // process more frames there to catch the first sharp one sooner.
  static const int _frameSkipStage2 = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    if (_skipFront) {
      _scanStage = 2;
      _statusMessage = 'Scan the EXPIRY DATE and LOT NO.';
    }
    _checkFirstTimeUser();
  }

  /// True when the barcode matched a known product, so the front side
  /// does not need to be scanned.
  bool get _skipFront => widget.knownProduct != null;

  /// Starts the expiry-side capture after a short refocus pause. Used when
  /// stage 1 is skipped (the normal flow does this from the Next Side button).
  void _armStage2() {
    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() {
        _stage2Ready = true;
        _stage2ReadyAt = DateTime.now();
        _expiryHits = 0;
        _showManualCapture = false;
      });
      Future.delayed(_stage2Timeout, () {
        if (mounted && !_hasNavigated) {
          setState(() => _showManualCapture = true);
        }
      });
    });
  }

  /// Fallback when the date can't be read automatically: the user takes the
  /// photo and Gemini reads it.
  Future<void> _manualCapture() async {
    if (_hasNavigated || _isNavigating) return;
    final raw = _lastBackText;
    _markAsScanned();
    await _captureAndNavigate(
      rawText: 'FRONT SIDE:\n$_stage1Text\n\nBACK/EXPIRY SIDE:\n$raw',
      backOcrText: raw,
      productName: _guessProductName(_stage1Text),
      expiryDate:
          ExpiryExtractor.extract(raw) ?? ExpiryExtractor.extract(_stage1Text),
    );
  }

  // ── First-time scan instructions ───────────────────────────────────────────

  Future<void> _checkFirstTimeUser() async {
    final prefs = await SharedPreferences.getInstance();
    final hasScannedBefore = prefs.getBool('has_scanned_before') ?? false;

    if (!mounted) return;

    setState(() {
      _showInstructions = !hasScannedBefore;
    });

    await _initCamera();
    if (_skipFront && !_showInstructions) _armStage2();
  }

  Future<void> _markAsScanned() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_scanned_before', true);
  }

  void _startScanning() {
    if (!mounted) return;
    setState(() {
      _showInstructions = false;
    });
    if (_skipFront) _armStage2();
  }

  // ── Torch ──────────────────────────────────────────────────────────────────

  Future<void> _toggleTorch() async {
    final controller = _cameraController;
    if (controller == null) return;

    try {
      final newMode = _isTorchOn ? FlashMode.off : FlashMode.torch;
      await controller.setFlashMode(newMode);
      if (!mounted) return;
      setState(() => _isTorchOn = !_isTorchOn);
    } catch (e) {
      debugPrint('Torch toggle error: $e');
    }
  }

  // ── App lifecycle ──────────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    if (state == AppLifecycleState.inactive) {
      controller.dispose();
      _cameraController = null;
      _isCameraInitialized = false;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  // ── Camera initialization ──────────────────────────────────────────────────

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        _updateStatus('No camera found on this device');
        return;
      }

      final controller = CameraController(
        cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );

      _cameraController = controller;
      await controller.initialize();

      try {
        await controller.setFocusMode(FocusMode.auto);
      } catch (e) {
        debugPrint('Autofocus setup error: $e');
      }

      if (!mounted) return;
      setState(() => _isCameraInitialized = true);

      _startStream();
    } catch (e) {
      debugPrint('Camera initialization error: $e');
      _updateStatus('Unable to start camera');
    }
  }

  // ── Camera OCR stream ──────────────────────────────────────────────────────

  void _startStream() {
    final controller = _cameraController;
    if (controller == null) return;

    try {
      controller.startImageStream((CameraImage image) async {
        _frameCount++;
        final skip = _scanStage == 2 ? _frameSkipStage2 : _frameSkip;
        if (_frameCount % skip != 0) return;
        if (_isProcessing || _hasNavigated || _isNavigating) return;
        if (_scanStage == 2 && !_stage2Ready) return;
        if (_showInstructions) return;

        _isProcessing = true;
        final stageAtCapture = _scanStage;

        try {
          final inputImage = _buildInputImage(image);
          if (inputImage == null) return;

          final recognized = await _textRecognizer.processImage(inputImage);
          final rawText = recognized.text.trim();

          if (_scanStage != stageAtCapture) {
            return;
          }

          // Stage 2: capture only when an expiry date is actually readable
          // in this frame (labelled, or two MM-YYYY dates with OCR digit
          // fixes), or after the timeout fallback so a capture still happens
          // and Gemini can read the photo.
          final looseBack = stageAtCapture == 2
              ? GeminiService.parseBackLoose(rawText)
              : (expiry: null, lot: null);

          if (stageAtCapture == 2) _lastBackText = rawText;

          if (stageAtCapture == 1 && rawText.length < 30) {
            return;
          }
          if (stageAtCapture == 2) {
            // Capture only when the SAME date is read in 2 frames. One missed
            // frame (blur, glare) is forgiven, so a steady label still
            // captures quickly while random text never does.
            final candidate =
                ExpiryExtractor.extract(rawText) ?? looseBack.expiry;
            if (candidate == null) {
              if (++_expiryMisses > 3) {
                _expiryCandidate = null;
                _expiryHits = 0;
              }
              return;
            }
            _expiryMisses = 0;
            if (candidate == _expiryCandidate) {
              _expiryHits++;
            } else {
              _expiryCandidate = candidate;
              _expiryHits = 1;
            }
            if (_expiryHits < _hitsNeeded) return;
          }

          // ── Stage 1 — single read is enough, no stability wait ─────────────

          if (stageAtCapture == 1) {
            _stage1Text = rawText;
            _updateStatus('Front scanned. Tap "Next Side".');
            return;
          }

          // ── Stage 2 — single read triggers capture immediately ─────────────

          final expiryFromStage2 = ExpiryExtractor.extract(rawText);
          final expiryFromStage1 = ExpiryExtractor.extract(_stage1Text);
          final finalExpiry =
              expiryFromStage2 ?? looseBack.expiry ?? expiryFromStage1;

          final mergedText = 'FRONT SIDE:\n'
              '$_stage1Text\n\n'
              'BACK/EXPIRY SIDE:\n'
              '$rawText';

          debugPrint('FRONT OCR:\n$_stage1Text');
          debugPrint('BACK OCR:\n$rawText');
          debugPrint('Extracted expiry: $finalExpiry');

          // No need to wait on this — don't delay the capture for a pref write.
          _markAsScanned();

          await _captureAndNavigate(
            rawText: mergedText,
            backOcrText: rawText, // the Stage 2 frame's own OCR text
            productName: _guessProductName(_stage1Text),
            expiryDate: finalExpiry,
          );
        } catch (e) {
          debugPrint('OCR error: $e');
        } finally {
          _isProcessing = false;
        }
      });
    } catch (e) {
      debugPrint('Image stream error: $e');
    }
  }

  // ── Capture final image and navigate ───────────────────────────────────────

  /// Stops the frame stream (if running) and waits briefly before taking the
  /// still photo. Calling takePicture() immediately after stopImageStream()
  /// can grab a frame mid-focus-adjustment or mid-motion, which is the main
  /// source of blurry captures — this settle delay gives the sensor a beat
  /// to lock focus/exposure first.
  Future<XFile> _takeSettledPicture(CameraController controller) async {
    if (controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
    await Future.delayed(const Duration(milliseconds: 250));
    return controller.takePicture();
  }

  Future<void> _captureAndNavigate({
    required String rawText,
    required String backOcrText,
    String? productName,
    String? expiryDate,
  }) async {
    if (_hasNavigated || !mounted) return;
    _hasNavigated = true;
    setState(() => _isNavigating = true);

    String? imagePath;

    try {
      final controller = _cameraController;
      if (controller == null || !controller.value.isInitialized) {
        throw Exception('Camera is not initialized');
      }

      final picture = await _takeSettledPicture(controller);
      imagePath = picture.path;

      debugPrint('Final back image captured: $imagePath');
    } catch (e) {
      debugPrint('Capture error: $e');
    }

    if (!mounted) return;

    if (imagePath == null) {
      setState(() {
        _isNavigating = false;
        _hasNavigated = false;
      });
      _updateStatus('Could not capture the expiry-side photo. Please try again.');
      return;
    }

    // Runs the front-label and expiry-label agents CONCURRENTLY — total
    // latency is bounded by whichever finishes slower, not the sum.
    final geminiFuture = GeminiService.analyzeMedicine(
      rawText: rawText,
      frontImagePath: _frontImagePath,
      backImagePath: imagePath,
      frontOcrText: _stage1Text,
      backOcrText: backOcrText,
      frontFuture: _frontGeminiFuture,
    );

    if (!mounted) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ResultScreen(
          result: ScanResult(
            rawText: rawText,
            productName: productName,
            expiryDate: expiryDate,
            imagePath: imagePath,
            frontImagePath: _frontImagePath,
            geminiFuture: geminiFuture,
            barcode: widget.barcode,
            knownProduct: widget.knownProduct,
          ),
        ),
      ),
    );
  }

  // ── Build ML Kit InputImage ────────────────────────────────────────────────

  InputImage? _buildInputImage(CameraImage image) {
    final controller = _cameraController;
    if (controller == null) return null;

    final camera = controller.description;
    InputImageRotation rotation;

    if (Platform.isIOS) {
      rotation = InputImageRotation.rotation0deg;
    } else {
      switch (camera.sensorOrientation) {
        case 90:
          rotation = InputImageRotation.rotation90deg;
          break;
        case 180:
          rotation = InputImageRotation.rotation180deg;
          break;
        case 270:
          rotation = InputImageRotation.rotation270deg;
          break;
        default:
          rotation = InputImageRotation.rotation0deg;
      }
    }

    final format = Platform.isAndroid
        ? InputImageFormat.nv21
        : InputImageFormat.bgra8888;

    final plane = image.planes.first;

    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  // ── Local product-name guess ───────────────────────────────────────────────

  String? _guessProductName(String text) {
    // Best guess: the brand line right before a form word
    // ("SymdexD" + "Syrup"). Short, searchable, and beats the ingredient list.
    final brand = GeminiService.guessBrandName(text);
    if (brand != null) return brand;

    final lines = text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final productLines = <String>[];

    for (final line in lines) {
      final lower = line.toLowerCase();

      if (lower.contains('ingredient')) break;
      if (lower.contains('direction')) break;
      if (lower.contains('warning')) break;
      if (lower.contains('caution')) break;
      if (lower.contains('barcode')) break;
      if (lower.contains('how to use')) break;

      if (lower.contains('exp')) continue;
      if (lower.contains('mfg')) continue;
      if (lower.contains('batch')) continue;
      if (lower.contains('lot')) continue;
      if (lower.contains('www.')) continue;
      if (lower.contains('http')) continue;
      if (lower.contains('ml)') || lower.contains('mg)')) continue;
      if (lower.contains('niacinamide')) continue;
      if (lower.contains('glutathione')) continue;
      if (lower.contains('alpha')) continue;

      if (line.length <= 3) continue;

      final alphaCount = line.replaceAll(RegExp(r'[^a-zA-Z]'), '').length;
      if (alphaCount < line.length * 0.5) continue;

      productLines.add(line);
      if (productLines.length >= 3) break;
    }

    return productLines.isEmpty ? null : productLines.join(' ');
  }

  // ── Status ─────────────────────────────────────────────────────────────────

  void _updateStatus(String message) {
    if (mounted) setState(() => _statusMessage = message);
  }

  // ── Dispose ────────────────────────────────────────────────────────────────

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_isTorchOn) {
      try {
        _cameraController?.setFlashMode(FlashMode.off);
      } catch (_) {}
    }
    _cameraController?.dispose();
    _textRecognizer.close();
    super.dispose();
  }

  // ── UI ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (!_isCameraInitialized || _cameraController == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 16),
              Text('Starting camera…', style: TextStyle(color: Colors.white70)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (!_showInstructions)
            GestureDetector(
              onTapUp: (details) async {
                final controller = _cameraController;
                if (controller == null || !controller.value.isInitialized) return;

                final box = context.findRenderObject() as RenderBox?;
                if (box == null) return;

                final localPosition = box.globalToLocal(details.globalPosition);
                final relative = Offset(
                  (localPosition.dx / box.size.width).clamp(0.0, 1.0),
                  (localPosition.dy / box.size.height).clamp(0.0, 1.0),
                );

                try {
                  await controller.setFocusPoint(relative);
                  await controller.setExposurePoint(relative);
                } catch (e) {
                  debugPrint('Tap-to-focus error: $e');
                }
              },
              child: CameraPreview(_cameraController!),
            ),

          if (_showInstructions)
            Container(
              color: Colors.black.withValues(alpha: 0.85),
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.document_scanner_rounded,
                        size: 60,
                        color: Color(0xFF4D7CFE),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'How to Scan',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        '1. Position the product inside the frame\n'
                        '2. Hold steady until the camera focuses\n'
                        '3. The product details will be recognized automatically',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, height: 1.6),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton(
                        onPressed: _startScanning,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4D7CFE),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Got it, Start Scanning',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (!_showInstructions) ...[
            const _ScanOverlay(),

            SafeArea(
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 56),
                    child: Column(
                      children: [
                        const SizedBox(height: 12),
                        const Text(
                          'Scan Products',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (!_skipFront)
                          Text(
                            'Step $_scanStage of 2',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 12,
                    top: 8,
                    child: GestureDetector(
                      onTap: _toggleTorch,
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _isTorchOn ? Colors.amber.shade600 : Colors.black45,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _isTorchOn ? Icons.flash_on : Icons.flash_off,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // The ONE instruction on screen (the old bottom message is gone).
            // Amber + product name for a known product, dark otherwise.
            Positioned(
              top: MediaQuery.of(context).padding.top + 76,
              left: 24,
              right: 24,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: _skipFront
                      ? Colors.amber.shade600
                      : Colors.black.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_skipFront && _scanStage == 2)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          ((widget.knownProduct?['name'] ??
                                  widget.knownProduct?['product_name'] ??
                                  'Product already in inventory')
                              .toString()),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.black87,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    Text(
                      _statusMessage,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _skipFront ? Colors.black : Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Center(
              child: Container(
                width: MediaQuery.of(context).size.width * 0.9,
                height: MediaQuery.of(context).size.height * 0.55,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _skipFront
                        ? Colors.amberAccent
                        : (_scanStage == 2 ? Colors.greenAccent : Colors.white),
                    width: 2.5,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),

            if (_isNavigating)
              Container(
                color: Colors.black87,
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Colors.white),
                      SizedBox(height: 16),
                      Text(
                        'Processing scan…',
                        style: TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),

            // ── Next Side button (Stage 1 only) ───────────────────────────────

            if (!_isNavigating && _scanStage == 1 && _stage1Text.isNotEmpty)
              Positioned(
                bottom: 110,
                left: 0,
                right: 0,
                child: Center(
                  child: GestureDetector(
                    onTap: () async {
                      try {
                        final controller = _cameraController;
                        if (controller != null) {
                          final photo = await _takeSettledPicture(controller);
                          _frontImagePath = photo.path;

                          // Start the FRONT Gemini call now, while the user
                          // flips the product, instead of waiting for the
                          // back-side capture.
                          _frontGeminiFuture =
                              GeminiService.startFrontAnalysis(
                            frontImagePath: photo.path,
                            frontOcrText: _stage1Text,
                          );
                        }
                      } catch (e) {
                        debugPrint('Front capture error: $e');
                      }

                      if (!mounted) return;
                      setState(() {
                        _scanStage = 2;
                        _stage2Ready = false;
                        _showManualCapture = false;
                        _expiryHits = 0;
                        _statusMessage =
                            'Scan the EXPIRY DATE and LOT NO.';
                      });

                      try {
                        final controller = _cameraController;
                        if (controller != null) {
                          await controller.setFocusMode(FocusMode.auto);
                          await controller.setFocusPoint(const Offset(0.5, 0.5));
                          await controller.setExposurePoint(const Offset(0.5, 0.5));
                        }
                      } catch (e) {
                        debugPrint('Focus reset error: $e');
                      }

                      _startStream();

                      // Brief pause so the camera can refocus on the new
                      // side before OCR is allowed to trigger a capture.
                      _armStage2();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.green.shade600,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.flip, color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Text(
                            'Next Side',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // ── Take photo (only if the date could not be read) ───────────────

            if (!_isNavigating && _scanStage == 2 && _showManualCapture)
              Positioned(
                bottom: 110,
                left: 0,
                right: 0,
                child: Center(
                  child: GestureDetector(
                    onTap: _manualCapture,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 32, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF4D7CFE),
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.camera_alt_outlined,
                              color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Text(
                            'Take photo',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // ── Cancel button ─────────────────────────────────────────────────

            if (!_isNavigating)
              Positioned(
                bottom: 40,
                left: 0,
                right: 0,
                child: Center(
                  child: GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.red.shade600,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.close, color: Colors.white, size: 18),
                          SizedBox(width: 8),
                          Text(
                            'Cancel',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ─── Overlay ──────────────────────────────────────────────────────────────────

class _ScanOverlay extends StatelessWidget {
  const _ScanOverlay();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _OverlayPainter());
  }
}

class _OverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final frameWidth = size.width * 0.9;
    final frameHeight = size.height * 0.55;

    final frameRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: frameWidth,
        height: frameHeight,
      ),
      const Radius.circular(14),
    );

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );
    canvas.drawRRect(
      frameRect,
      Paint()
        ..color = Colors.transparent
        ..blendMode = BlendMode.clear,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}