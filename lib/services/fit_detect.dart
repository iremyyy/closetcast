import 'dart:io';
import 'dart:math';

import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/models.dart';
import 'autotag.dart';

/// One garment found in an outfit photo, with the best closet match (if any).
class DetectedGarment {
  final String cropPath; // cropped garment image (app temp storage)
  Category category;
  int warmth;
  bool waterproof;
  int? colorValue;
  final List<String> labels;

  /// Closest existing closet item, or null → treat as new.
  ClothingItem? match;

  /// Auto-generated editable name for the "add as new" path.
  String suggestedName;

  DetectedGarment({
    required this.cropPath,
    required this.category,
    required this.warmth,
    required this.waterproof,
    required this.colorValue,
    required this.labels,
    required this.suggestedName,
    this.match,
  });
}

/// Detects individual garments in a full-outfit photo, entirely on-device:
/// ML Kit object detection finds regions, each crop is re-analyzed with the
/// same labeling+color pipeline used for single items, then matched against
/// the closet by category + color similarity.
///
/// Detection is best-effort by design: a clear mirror photo typically yields
/// 2-4 garments; everything goes through a user confirmation sheet anyway.
class FitDetectService {
  static Future<List<DetectedGarment>> analyzeOutfitPhoto(
      String photoPath, List<ClothingItem> closet) async {
    final results = <DetectedGarment>[];
    final tempDir = await getTemporaryDirectory();

    // 1) Find object regions.
    List<DetectedObject> objects = [];
    try {
      final detector = ObjectDetector(
        options: ObjectDetectorOptions(
          mode: DetectionMode.single,
          classifyObjects: true,
          multipleObjects: true,
        ),
      );
      objects =
          await detector.processImage(InputImage.fromFilePath(photoPath));
      await detector.close();
    } catch (_) {
      // Model unavailable — fall through to whole-image analysis.
    }

    img.Image? original;
    try {
      original = img.decodeImage(await File(photoPath).readAsBytes());
    } catch (_) {}

    // 2) Crop each region and run the single-item pipeline on it.
    if (original != null && objects.isNotEmpty) {
      for (final obj in objects.take(6)) {
        try {
          final box = obj.boundingBox;
          final x = box.left.round().clamp(0, original.width - 1);
          final y = box.top.round().clamp(0, original.height - 1);
          final w = box.width.round().clamp(1, original.width - x);
          final h = box.height.round().clamp(1, original.height - y);
          // Skip slivers — usually detection noise.
          if (w < original.width * 0.1 || h < original.height * 0.1) continue;

          final crop = img.copyCrop(original, x: x, y: y, width: w, height: h);
          final cropPath =
              p.join(tempDir.path, 'crop-${const Uuid().v4()}.jpg');
          await File(cropPath).writeAsBytes(img.encodeJpg(crop, quality: 85));

          final tag = await AutoTagService.analyze(cropPath);
          if (tag.category == null) continue; // not recognizably a garment
          results.add(_toGarment(cropPath, tag));
        } catch (_) {
          continue;
        }
      }
    }

    // 3) Fallback: nothing detected region-wise → analyze the whole photo
    //    and offer a single garment guess so the flow still works.
    if (results.isEmpty) {
      final tag = await AutoTagService.analyze(photoPath);
      if (tag.category != null) {
        results.add(_toGarment(photoPath, tag));
      }
    }

    // 4) De-duplicate same-category detections (mirror photos often yield
    //    overlapping boxes for the same garment).
    final seen = <Category>{};
    final deduped = <DetectedGarment>[];
    for (final g in results) {
      if (g.category == Category.accessory || seen.add(g.category)) {
        deduped.add(g);
      }
    }

    // 5) Match against the closet.
    for (final g in deduped) {
      g.match = _bestMatch(g, closet);
    }
    return deduped;
  }

  static DetectedGarment _toGarment(String cropPath, AutoTagResult tag) {
    final cat = tag.category!;
    return DetectedGarment(
      cropPath: cropPath,
      category: cat,
      warmth: tag.warmth ?? 2,
      waterproof: tag.waterproof,
      colorValue: tag.dominantColor,
      labels: tag.rawLabels,
      suggestedName:
          '${tag.dominantColor != null ? '${colorName(tag.dominantColor!)} ' : ''}${_catNoun(cat)}',
    );
  }

  static String _catNoun(Category c) => switch (c) {
        Category.top => 'top',
        Category.bottom => 'bottoms',
        Category.dress => 'dress',
        Category.jacket => 'jacket',
        Category.shoes => 'shoes',
        Category.accessory => 'accessory',
      };

  /// Nearest closet item of the same category within a color threshold.
  static ClothingItem? _bestMatch(
      DetectedGarment g, List<ClothingItem> closet) {
    ClothingItem? best;
    double bestDist = double.infinity;
    for (final item in closet) {
      if (item.category != g.category) continue;
      if (g.colorValue == null || item.colorValue == null) continue;
      final d = colorDistance(g.colorValue!, item.colorValue!);
      if (d < bestDist) {
        bestDist = d;
        best = item;
      }
    }
    // ~90 in RGB space ≈ "same garment under different lighting".
    return bestDist <= 90 ? best : null;
  }

  static double colorDistance(int a, int b) {
    final dr = ((a >> 16) & 0xFF) - ((b >> 16) & 0xFF);
    final dg = ((a >> 8) & 0xFF) - ((b >> 8) & 0xFF);
    final db = (a & 0xFF) - (b & 0xFF);
    return sqrt((dr * dr + dg * dg + db * db).toDouble());
  }

  /// Rough human color name from an ARGB int (for suggested item names).
  static String colorName(int argb) {
    final r = (argb >> 16) & 0xFF, g = (argb >> 8) & 0xFF, b = argb & 0xFF;
    final maxC = max(r, max(g, b)), minC = min(r, min(g, b));
    final lum = (maxC + minC) / 2;
    if (maxC - minC < 25) {
      if (lum < 60) return 'Black';
      if (lum < 130) return 'Gray';
      if (lum < 200) return 'Light gray';
      return 'White';
    }
    // Hue buckets.
    final double hue;
    final delta = (maxC - minC).toDouble();
    if (maxC == r) {
      hue = 60 * (((g - b) / delta) % 6);
    } else if (maxC == g) {
      hue = 60 * (((b - r) / delta) + 2);
    } else {
      hue = 60 * (((r - g) / delta) + 4);
    }
    final h = (hue + 360) % 360;
    if (h < 20 || h >= 345) return 'Red';
    if (h < 45) return 'Orange';
    if (h < 70) return 'Yellow';
    if (h < 160) return 'Green';
    if (h < 200) return 'Teal';
    if (h < 260) return 'Blue';
    if (h < 300) return 'Purple';
    return 'Pink';
  }
}
