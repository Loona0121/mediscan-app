import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/batch_service.dart';
import 'scan.dart';

/// Step 0 of the scan flow: read the product barcode.
///
///  - barcode found in `products`  -> ScanScreen skips the front capture
///  - barcode not found            -> ScanScreen runs the full two-side scan
///  - "No barcode" button          -> ScanScreen runs exactly as before
class BarcodeScanScreen extends StatefulWidget {
  const BarcodeScanScreen({super.key});

  @override
  State<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends State<BarcodeScanScreen> {
  // Retail product barcodes only, so random 2D codes or lot barcodes
  // on the pack are ignored.
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
    ],
  );

  bool _handled = false;
  bool _isTorchOn = false;
  String _status = 'Point the camera at the product barcode';

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (!mounted) return;
      setState(() => _isTorchOn = !_isTorchOn);
    } catch (e) {
      debugPrint('Torch toggle error: $e');
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) return;
    if (capture.barcodes.isEmpty) return;

    final code = BatchService.normalizeBarcode(capture.barcodes.first.rawValue);
    if (code == null) return;

    _handled = true;
    if (mounted) setState(() => _status = 'Checking product…');

    Map<String, dynamic>? product;
    try {
      product = await BatchService.findProductByBarcode(code);
    } catch (e) {
      // Lookup failed (offline?). Treat as a new product; saving re-checks
      // the barcode anyway, so nothing gets duplicated.
      debugPrint('Barcode lookup error: $e');
    }

    await _goToScan(barcode: code, product: product);
  }

  Future<void> _goToScan({String? barcode, Map<String, dynamic>? product}) async {
    _handled = true;

    // Release the camera before ScanScreen opens it.
    try {
      await _controller.stop();
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 200));

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ScanScreen(barcode: barcode, knownProduct: product),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),

          // Aiming frame
          IgnorePointer(
            child: Center(
              child: Container(
                width: size.width * 0.85,
                height: size.height * 0.22,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 2.5),
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),

          // Title + torch
          SafeArea(
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 56),
                  child: Column(
                    children: [
                      const SizedBox(height: 12),
                      const Text(
                        'Scan Barcode',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'STEP 1  •  SCAN THE PRODUCT BARCODE',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 11,
                          letterSpacing: 1.2,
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
                        color: _isTorchOn
                            ? Colors.amber.shade600
                            : Colors.black45,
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

          // Status pill
          Align(
            alignment: const Alignment(0, 0.35),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _status,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ),
          ),

          // No barcode -> old flow
          Positioned(
            bottom: 110,
            left: 0,
            right: 0,
            child: Center(
              child: GestureDetector(
                onTap: _handled ? null : () => _goToScan(),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.blueGrey.shade700,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.document_scanner_outlined,
                          color: Colors.white, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'No barcode? Scan the label',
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

          // Cancel
          Positioned(
            bottom: 40,
            left: 0,
            right: 0,
            child: Center(
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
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
      ),
    );
  }
}