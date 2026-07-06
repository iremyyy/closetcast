import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:palette_generator/palette_generator.dart';

import '../data/models.dart';

/// Result of on-device auto-tagging for a newly photographed garment.
/// Every field is a *suggestion* — the UI pre-fills but the user can edit.
class AutoTagResult {
  final Category? category;
  final int? warmth;
  final bool waterproof;
  final int? dominantColor;
  final List<String> rawLabels;

  const AutoTagResult({
    this.category,
    this.warmth,
    this.waterproof = false,
    this.dominantColor,
    this.rawLabels = const [],
  });
}

/// On-device auto-tagging with Google ML Kit image labeling (free, offline)
/// + dominant-color extraction. Never throws: failures return an empty result
/// so saving is never blocked.
class AutoTagService {
  /// label keyword -> (category, suggested warmth, waterproof)
  static const _labelMap = <String, (Category, int, bool)>{
    'jacket': (Category.jacket, 3, false),
    'coat': (Category.jacket, 4, false),
    'raincoat': (Category.jacket, 2, true),
    'blazer': (Category.jacket, 2, false),
    'outerwear': (Category.jacket, 3, false),
    'hoodie': (Category.top, 3, false),
    'sweater': (Category.top, 3, false),
    'sweatshirt': (Category.top, 3, false),
    'shirt': (Category.top, 2, false),
    't-shirt': (Category.top, 1, false),
    'top': (Category.top, 1, false),
    'blouse': (Category.top, 1, false),
    'jeans': (Category.bottom, 2, false),
    'trousers': (Category.bottom, 2, false),
    'pants': (Category.bottom, 2, false),
    'shorts': (Category.bottom, 1, false),
    'skirt': (Category.bottom, 1, false),
    'leggings': (Category.bottom, 2, false),
    'dress': (Category.dress, 2, false),
    'gown': (Category.dress, 2, false),
    'shoe': (Category.shoes, 2, false),
    'footwear': (Category.shoes, 2, false),
    'sneaker': (Category.shoes, 2, false),
    'boot': (Category.shoes, 4, true),
    'sandal': (Category.shoes, 1, false),
    'heel': (Category.shoes, 1, false),
    'scarf': (Category.accessory, 4, false),
    'hat': (Category.accessory, 2, false),
    'cap': (Category.accessory, 1, false),
    'glove': (Category.accessory, 4, false),
    'sock': (Category.accessory, 2, false),
    'bag': (Category.accessory, 1, false),
    'umbrella': (Category.accessory, 1, true),
  };

  static Future<AutoTagResult> analyze(String imagePath) async {
    Category? category;
    int? warmth;
    bool waterproof = false;
    final rawLabels = <String>[];

    // 1) Garment type via ML Kit on-device labeling.
    ImageLabeler? labeler;
    try {
      labeler = ImageLabeler(
          options: ImageLabelerOptions(confidenceThreshold: 0.5));
      final input = InputImage.fromFilePath(imagePath);
      final labels = await labeler.processImage(input);
      labels.sort((a, b) => b.confidence.compareTo(a.confidence));
      for (final l in labels) {
        rawLabels.add(l.label);
        if (category != null) continue;
        final key = l.label.toLowerCase();
        for (final entry in _labelMap.entries) {
          if (key.contains(entry.key)) {
            category = entry.value.$1;
            warmth = entry.value.$2;
            waterproof = entry.value.$3;
            break;
          }
        }
      }
    } catch (_) {
      // Detection unavailable (e.g. first run before the model downloads):
      // fall through to manual entry.
    } finally {
      try {
        await labeler?.close();
      } catch (_) {}
    }

    // 2) Dominant color for the swatch/tag.
    int? dominant;
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        FileImage(File(imagePath)),
        maximumColorCount: 8,
      );
      final c = palette.dominantColor?.color;
      // toARGB32 keeps the stored value a plain int (Color.value is deprecated).
      if (c != null) dominant = c.toARGB32();
    } catch (_) {}

    return AutoTagResult(
      category: category,
      warmth: warmth,
      waterproof: waterproof,
      dominantColor: dominant,
      rawLabels: rawLabels.take(5).toList(),
    );
  }
}
