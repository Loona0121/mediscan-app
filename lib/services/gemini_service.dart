import '../constants/env.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:image/image.dart' as img;

class GeminiService {
  static const String apiKey = Env.geminiKey;

  // ---------------------------------------------------------------------------
  // Model (created once, reused for every call)
  // ---------------------------------------------------------------------------

  static GenerativeModel? _model;

  static GenerativeModel get _geminiModel => _model ??= GenerativeModel(
        model: 'gemini-flash-lite-latest',
        apiKey: apiKey,
        generationConfig: GenerationConfig(
          responseMimeType: 'application/json',
          temperature: 0,
          maxOutputTokens: 300,
        ),
      );

  // ---------------------------------------------------------------------------
  // Image compression
  // ---------------------------------------------------------------------------

  static Future<Uint8List?> _compressImage(
    String path, {
    int maxSide = 800,
    int quality = 80,
  }) async {
    try {
      final sw = Stopwatch()..start();
      final bytes = await File(path).readAsBytes();
      final out =
          await compute(_compressBytes, <dynamic>[bytes, maxSide, quality]);
      debugPrint('⏱ compress ${maxSide}px: ${sw.elapsedMilliseconds} ms');
      return out;
    } catch (e) {
      debugPrint('Image compression failed, using original: $e');
      try {
        return await File(path).readAsBytes();
      } catch (_) {
        return null;
      }
    }
  }

  static Uint8List _compressBytes(List<dynamic> args) {
    final bytes = args[0] as Uint8List;
    final maxSide = args[1] as int;
    final quality = args[2] as int;

    var decoded = img.decodeImage(bytes);
    if (decoded == null) return bytes;

    // Fix sideways phone photos (EXIF rotation).
    decoded = img.bakeOrientation(decoded);

    // Only downscale, never upscale.
    if (decoded.width > maxSide || decoded.height > maxSide) {
      decoded = decoded.width >= decoded.height
          ? img.copyResize(decoded, width: maxSide)
          : img.copyResize(decoded, height: maxSide);
    }

    return Uint8List.fromList(img.encodeJpg(decoded, quality: quality));
  }

  // ---------------------------------------------------------------------------
  // OCR-first parsing (expiry + lot) — fast, free, no network
  // ---------------------------------------------------------------------------

  static const Map<String, int> _months = {
    'JAN': 1, 'FEB': 2, 'MAR': 3, 'APR': 4, 'MAY': 5, 'JUN': 6,
    'JUL': 7, 'AUG': 8, 'SEP': 9, 'OCT': 10, 'NOV': 11, 'DEC': 12,
  };

  static String _ym(int year, int month) {
    if (year < 100) year += 2000;
    return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
  }

  static String? _parseDate(String s) {
    final t = s.toUpperCase();

    final named = RegExp(
      r'(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)[A-Z]*\.?[\s\-/.]*(\d{4}|\d{2})\b',
    ).firstMatch(t);
    if (named != null) {
      final m = _months[named.group(1)!]!;
      return _ym(int.parse(named.group(2)!), m);
    }

    final dmy = RegExp(r'\b(\d{1,2})[\s\-/.](\d{1,2})[\s\-/.](\d{4}|\d{2})\b')
        .firstMatch(t);
    if (dmy != null) {
      final m = int.parse(dmy.group(2)!);
      if (m >= 1 && m <= 12) return _ym(int.parse(dmy.group(3)!), m);
    }

    final ymd = RegExp(r'\b(20\d{2})[\s\-/.](\d{1,2})\b').firstMatch(t);
    if (ymd != null) {
      final m = int.parse(ymd.group(2)!);
      if (m >= 1 && m <= 12) return _ym(int.parse(ymd.group(1)!), m);
    }

    final my = RegExp(r'\b(\d{1,2})[\s\-/.](\d{4}|\d{2})\b').firstMatch(t);
    if (my != null) {
      final m = int.parse(my.group(1)!);
      if (m >= 1 && m <= 12) return _ym(int.parse(my.group(2)!), m);
    }

    return null;
  }

  /// Finds the expiry date in OCR text. Only looks right after an
  /// EXP/EXPIRY/BEST BEFORE/USE BEFORE/BB/E: label, so MFG dates are ignored.
  static String? parseExpiryFromOcr(String? text) {
    if (text == null || text.trim().isEmpty) return null;

    final label = RegExp(
      r'(?:\bEXP(?:IRY)?\.?(?:\s*DATE)?|BEST\s*BEFORE|USE\s*BEFORE|\bBB\b|\bE\s*[:.])\s*[:.\-]?\s*',
      caseSensitive: false,
    );

    for (final m in label.allMatches(text)) {
      final end = (m.end + 20).clamp(0, text.length);
      final window = text.substring(m.end, end);
      final parsed = _parseDate(window);
      if (parsed != null) return parsed;
    }
    return null;
  }

  /// Finds the lot/batch code in OCR text. Must contain at least one digit.
  static String? parseLotFromOcr(String? text) {
    if (text == null || text.trim().isEmpty) return null;

    final re = RegExp(
      r'(?:\bLOT\s*(?:NO\.?|NUMBER|#)?|\bBATCH\s*(?:NO\.?|NUMBER|#)?|\bB\.?\s*NO\.?|\bB/N)\s*[:.\-]?\s*([A-Z0-9][A-Z0-9\-/]{2,19})',
      caseSensitive: false,
    );

    for (final m in re.allMatches(text)) {
      final code = m.group(1)!.toUpperCase();
      if (RegExp(r'\d').hasMatch(code)) return code;
    }
    return null;
  }

  // Fixes common OCR digit mistakes (O->0, G->0, I->1, ...) inside date tokens.
static const _digitFix = {
  'O': '0', 'o': '0', 'Q': '0', 'D': '0', 'G': '0',
  'I': '1', 'l': '1', '|': '1', 'S': '5', 'B': '8',
};
static String _fixDigits(String s) =>
    s.split('').map((c) => _digitFix[c] ?? c).join();

/// Label-free fallback: ML Kit often reads values and labels as separate
/// blocks, so "Exp. Date:" is not next to the date. Takes the latest of
/// 2+ MM-YYYY dates as expiry, and a lone 6-10 digit number as the lot.
static ({String? expiry, String? lot}) parseBackLoose(String? text) {
  if (text == null || text.trim().isEmpty) return (expiry: null, lot: null);

  final dateRe = RegExp(
    r'(?<![A-Za-z0-9])([0-9OoQDGIlSB]{2})\s*[-/.]\s*([0-9OoQDGIlSB]{4})(?![A-Za-z0-9])',
  );
  final dates = <DateTime>[];
  for (final m in dateRe.allMatches(text)) {
    final mm = int.tryParse(_fixDigits(m.group(1)!));
    final yy = int.tryParse(_fixDigits(m.group(2)!));
    if (mm == null || yy == null || mm < 1 || mm > 12) continue;
    if (yy < 2020 || yy > 2060) continue;
    dates.add(DateTime(yy, mm));
  }
  dates.sort();
  String? expiry;
  if (dates.length >= 2) {
    expiry = _ym(dates.last.year, dates.last.month);
  }

  String? lot;
  final nums = RegExp(r'(?<![A-Za-z0-9+])\d{6,10}(?![A-Za-z0-9])')
      .allMatches(text)
      .map((m) => m.group(0)!)
      .toSet();
  if (nums.length == 1) lot = nums.first;

  return (expiry: expiry, lot: lot);
}

/// Local brand-name guess: the line right before a form word
/// (Syrup, Tablet, ...). "SymdexD / Syrup" -> "SymdexD Syrup".
static String? guessBrandName(String? frontText) {
  if (frontText == null) return null;
  final lines = frontText
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  final form = RegExp(
    r'^(syrup|tablets?|capsules?|suspension|drops|cream|ointment|gel|solution|sachet|lotion|spray)$',
    caseSensitive: false,
  );
  for (var i = 1; i < lines.length; i++) {
    if (form.hasMatch(lines[i]) &&
        lines[i - 1].length >= 3 &&
        lines[i - 1].length <= 30) {
      return '${lines[i - 1]} ${lines[i]}';
    }
  }
  return null;
}

  // ---------------------------------------------------------------------------
  // Gemini call (10s timeout, quick retry, retries only on transient errors)
  // ---------------------------------------------------------------------------

static Future<Map<String, dynamic>> _callGemini(List<Part> parts) async {
  const maxAttempts = 2;
  for (var attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      final response = await _geminiModel
          .generateContent([Content.multi(parts)]).timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw Exception('Gemini timeout'),
      );
      final text = response.text ?? '{}';
      debugPrint('Gemini raw: $text');
      final cleaned =
          text.replaceAll('```json', '').replaceAll('```', '').trim();
      return jsonDecode(cleaned) as Map<String, dynamic>;
    } catch (e) {
      final msg = e.toString();
      debugPrint('Gemini error (attempt $attempt): $msg');
      final retryable = msg.contains('429') ||
          msg.contains('503') ||
          msg.contains('UNAVAILABLE');
      if (retryable && attempt < maxAttempts) {
        await Future.delayed(const Duration(seconds: 1));
        continue;
      }
      return {};
    }
  }
  return {};
}

  // ---------------------------------------------------------------------------
  // Two small calls that run at the same time
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> _runFrontCall(
    String path,
    String ocrText,
  ) async {
    final bytes = await _compressImage(path, maxSide: 800, quality: 80);
    if (bytes == null) return <String, dynamic>{};

    final sw = Stopwatch()..start();
    final result = await _callGemini([
      TextPart(_buildFrontPrompt(ocrText)),
      TextPart('FRONT IMAGE:'),
      DataPart('image/jpeg', bytes),
    ]);
    debugPrint('⏱ Gemini FRONT call: ${sw.elapsedMilliseconds} ms');
    return result;
  }

  static Future<Map<String, dynamic>> _runBackCall(
    String path, {
    required bool needExpiry,
    required bool needLot,
  }) async {
    final bytes = await _compressImage(path, maxSide: 1280, quality: 85);
    if (bytes == null) return <String, dynamic>{};

    final sw = Stopwatch()..start();
    final result = await _callGemini([
      TextPart(_buildBackPrompt(needExpiry: needExpiry, needLot: needLot)),
      TextPart('BACK IMAGE:'),
      DataPart('image/jpeg', bytes),
    ]);
    debugPrint('⏱ Gemini BACK call: ${sw.elapsedMilliseconds} ms');
    return result;
  }

  // ---------------------------------------------------------------------------
  // Main entry point
  // ---------------------------------------------------------------------------

  /// Starts the FRONT analysis right away so it can run while the user is
  /// still flipping the product. Pass the returned future to
  /// [analyzeMedicine] as `frontFuture`.
  static Future<Map<String, dynamic>> startFrontAnalysis({
    required String frontImagePath,
    required String frontOcrText,
  }) {
    return _runFrontCall(frontImagePath, frontOcrText);
  }

  static Future<Map<String, dynamic>> analyzeMedicine({
    required String rawText,
    String? frontImagePath,
    String? backImagePath,
    String? frontOcrText,
    String? backOcrText,
    Future<Map<String, dynamic>>? frontFuture,
  }) async {
    final hasFront = frontImagePath != null && frontImagePath.isNotEmpty;
    final hasBack = backImagePath != null && backImagePath.isNotEmpty;
    if (!hasFront && !hasBack) return {};

    final total = Stopwatch()..start();

    // 1) Try to get expiry + lot straight from the back OCR text.
  final loose = parseBackLoose(backOcrText);
  final ocrExpiry = parseExpiryFromOcr(backOcrText) ?? loose.expiry;
  final ocrLot = parseLotFromOcr(backOcrText) ?? loose.lot;
    debugPrint('OCR parse -> expiry: $ocrExpiry, lot: $ocrLot');

    // 2) Only ask Gemini about the back for what OCR could not find.
    final needExpiry = ocrExpiry == null;
    final needLot = ocrLot == null;
    final needBackCall = hasBack && (needExpiry || needLot);

    // 3) Front and back calls run at the same time.
    // If the front call was already started early, reuse it.
    final frontResult = frontFuture ??
        (hasFront
            ? _runFrontCall(frontImagePath!, frontOcrText ?? rawText)
            : Future<Map<String, dynamic>>.value(<String, dynamic>{}));
    final backFuture = needBackCall
        ? _runBackCall(
            backImagePath!,
            needExpiry: needExpiry,
            needLot: needLot,
          )
        : Future<Map<String, dynamic>>.value(<String, dynamic>{});

    final results = await Future.wait<Map<String, dynamic>>([
      frontResult,
      backFuture,
    ]);

    final result = <String, dynamic>{...results[0]};
    final back = results[1];

    // 4) Merge: OCR values win when found, otherwise use Gemini's.
    String geminiExpiry = (back['expiry_date'] ?? '').toString().trim();
    if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(geminiExpiry)) {
      geminiExpiry = '';
    }
    final geminiLot =
        (back['lot_number'] ?? '').toString().trim().toUpperCase();

    result['expiry_date'] = ocrExpiry ?? geminiExpiry;
    result['lot_number'] = ocrLot ?? geminiLot;

    if ((result['product_name'] ?? '').toString().trim().isEmpty) {
  final guess = guessBrandName(frontOcrText ?? rawText);
  if (guess != null) {
    result['product_name'] = guess;
    result['search_query'] = guess;
    result['image_search_query'] = guess;
  }
}

    debugPrint('⏱ analyzeMedicine total: ${total.elapsedMilliseconds} ms');
    return result;
  }

  // ---------------------------------------------------------------------------
  // Prompts
  // ---------------------------------------------------------------------------

  static String _buildFrontPrompt(String frontOcr) {
    return '''
You are analyzing the FRONT of a medicine or pharmacy product package.
The OCR text below is only a hint and may be wrong. If it conflicts with the image, trust the image.

OCR TEXT FROM FRONT:
$frontOcr

Extract these fields:

product_name: BRAND NAME + STRENGTH + FORM, as listed in a pharmacy.
- Brand name = the LARGEST/BOLDEST text on the front.
- Add strength (e.g. "500 mg", "10 mg/5 mL") ONLY if clearly printed. NEVER guess it.
- If several strengths are printed (combination products), leave strength out: brand + form only, e.g. "Symdex-D Syrup".
- Add form (Tablet, Capsule, Syrup, Drops, etc.) only if clearly visible.
- EXCLUDE generic/chemical name, manufacturer name, and color/variant words.
- Title Case. If the brand is too blurry to read, return "".

search_query: 2-4 words, brand + form (e.g. "Allerkid Drops"). No dosage, generic, or manufacturer names. If form is not visible, brand only.

image_search_query: 3-6 words used only to find the exact product photo online. Brand + form + variant/color/scent/line printed on the pack (e.g. "Belfour Underarm Spray Pink", "Head & Shoulders Shampoo Cool Menthol", "Clircaf Syrup Strawberry").
- Include a color word only if the product line uses color to tell variants apart and it is clearly visible.
- NEVER include generic, ingredient, or botanical names (e.g. Lagundi, Vitex, Paracetamol), dosage, or manufacturer names.

category: EXACTLY one of "Branded" (distinct trade name), "Generics" (plain chemical name only), "Pharmacy Convenience" (non-medicine personal care: deodorant, lotion, soap, wash, spray, shampoo).

form: one of "Syrup","Tablet","Capsule","Drops","Suspension","Cream","Lotion","Spray","Ointment","Powder","Injection","Lozenge","Roll On","Shampoo","Soap","Wash","Deodorant". Read it off the pack, or "" if not visible.

Return ONLY a JSON object with these keys: product_name, search_query, image_search_query, category, form

Examples:
{"product_name":"Symdex-D Syrup","search_query":"Symdex-D Syrup","image_search_query":"Symdex-D Syrup","category":"Branded","form":"Syrup"}
{"product_name":"Belfour Underarm Spray","search_query":"Belfour Underarm Spray","image_search_query":"Belfour Underarm Spray Pink","category":"Pharmacy Convenience","form":"Spray"}
{"product_name":"Cepham 100 mg/mL Drops","search_query":"Cepham Drops","image_search_query":"Cepham Drops","category":"Branded","form":"Drops"}
''';
  }

  static String _buildBackPrompt({
    required bool needExpiry,
    required bool needLot,
  }) {
    final b = StringBuffer();
    b.writeln(
        'You are reading the BACK label of a medicine or pharmacy product package.');
    b.writeln('Extract these fields:');
    b.writeln();

    final keys = <String>[];

    if (needExpiry) {
      keys.add('expiry_date');
      b.writeln('''expiry_date: look for EXPIRY, EXP, BEST BEFORE, USE BEFORE, BB, or "E:".
- IGNORE MFG / MANUFACTURED / PRODUCTION / PROD DATE or "M:".
- "M:MAY2026 E:MAY2028" -> "2028-05".
- Return YYYY-MM. If not visible, blurry, or ambiguous, return "".
''');
    }

    if (needLot) {
      keys.add('lot_number');
      b.writeln('''lot_number: look for LOT, LOT NO., BATCH NO., BATCH, B.NO., B/N.
- Copy exactly as printed (letters + digits), e.g. "A12345".
- NOT dates, prices, barcodes, or FDA registration numbers.
- If not clearly visible or unsure of any character, return "". NEVER guess.
''');
    }

    b.writeln('Return ONLY a JSON object with these keys: ${keys.join(', ')}');
    return b.toString();
  }

  // ---------------------------------------------------------------------------
  // Image search query helper
  // ---------------------------------------------------------------------------

  /// The best query to use for online image search. Prefers the richer
  /// `image_search_query` (brand + form + variant/color) when Gemini
  /// provided one, and falls back to `product_name + form` otherwise.
  static String buildImageSearchQuery(Map<String, dynamic> result) {
    final rich = (result['image_search_query'] ?? '').toString().trim();
    if (rich.isNotEmpty) return rich;

    final productName = (result['product_name'] ?? '').toString().trim();
    final form = (result['form'] ?? '').toString().trim();

    if (productName.isEmpty) return '';
    if (form.isEmpty) return productName;

    if (productName.toLowerCase().contains(form.toLowerCase())) {
      return productName;
    }

    return '$productName $form';
  }
}