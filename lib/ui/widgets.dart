import 'dart:io';

import 'package:flutter/material.dart';

import '../data/models.dart';

/// Emoji for a clothing item, from its name first, category as fallback.
String emojiForItem(ClothingItem item) {
  final n = item.name.toLowerCase();
  const byKeyword = <String, String>{
    'hoodie': '🧥',
    'sweater': '🧶',
    'gym': '🎽',
    'blouse': '👚',
    'shirt': '👕',
    'jeans': '👖',
    'trouser': '👖',
    'legging': '👖',
    'shorts': '🩳',
    'coat': '🧥',
    'puffer': '🧥',
    'shell': '🧥',
    'wind': '🧥',
    'boot': '🥾',
    'sandal': '🩴',
    'sneaker': '👟',
    'heel': '👠',
    'scarf': '🧣',
    'beanie': '🧢',
    'cap': '🧢',
    'hat': '👒',
    'glove': '🧤',
    'sock': '🧦',
    'umbrella': '☂️',
  };
  for (final e in byKeyword.entries) {
    if (n.contains(e.key)) return e.value;
  }
  return switch (item.category) {
    Category.top => '👕',
    Category.bottom => '👖',
    Category.dress => '👗',
    Category.jacket => '🧥',
    Category.shoes => '👟',
    Category.accessory => '🧢',
  };
}

/// Small square thumbnail: photo if present, otherwise an emoji tile on the
/// item's color.
class ItemThumb extends StatelessWidget {
  final ClothingItem item;
  final double size;
  const ItemThumb(this.item, {super.key, this.size = 56});

  @override
  Widget build(BuildContext context) {
    final color = item.colorValue != null
        ? Color(item.colorValue!)
        : Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget child;
    if (item.photoPath != null && File(item.photoPath!).existsSync()) {
      child = Image.file(File(item.photoPath!),
          width: size, height: size, fit: BoxFit.cover);
    } else {
      // Soften the raw garment color so the emoji reads on top of it.
      final bg = Color.lerp(
          color, Theme.of(context).colorScheme.surface, 0.35)!;
      child = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [bg, color],
          ),
        ),
        child: Center(
          child: Text(
            emojiForItem(item),
            style: TextStyle(fontSize: size * 0.45),
          ),
        ),
      );
    }
    return ClipRRect(borderRadius: BorderRadius.circular(12), child: child);
  }
}

/// Compact chip with thumbnail + name, used in outfit cards and logs.
class ItemChip extends StatelessWidget {
  final ClothingItem item;
  const ItemChip(this.item, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ItemThumb(item, size: 28),
          const SizedBox(width: 6),
          Flexible(
            child: Text(item.name,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

/// Warmth indicator: 1-5 flames.
class WarmthDots extends StatelessWidget {
  final int warmth;
  const WarmthDots(this.warmth, {super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        5,
        (i) => Icon(
          Icons.local_fire_department,
          size: 14,
          color: i < warmth
              ? Colors.deepOrange
              : Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
    );
  }
}
