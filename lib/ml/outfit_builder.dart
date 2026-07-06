import 'dart:math';

import '../data/models.dart';
import 'engine.dart';

/// A fully assembled recommendation card.
class OutfitRec {
  final List<ClothingItem> items;
  final double totalWarmth;
  final String reason;
  const OutfitRec(this.items, this.totalWarmth, this.reason);

  List<String> get itemIds => items.map((i) => i.id).toList();
}

/// The separate jacket verdict for the Today screen.
class JacketVerdict {
  final bool takeJacket;
  final ClothingItem? jacket;
  final String reason;
  const JacketVerdict(this.takeJacket, this.jacket, this.reason);
}

class OutfitBuilder {
  final ComfortModel model;
  final List<ClothingItem> closet;
  final String occasion; // active occasion filter, e.g. 'casual'
  final Random _rng;

  OutfitBuilder({
    required this.model,
    required this.closet,
    this.occasion = 'casual',
    int? seed,
  }) : _rng = Random(seed ?? DateTime.now().millisecondsSinceEpoch);

  Map<String, ClothingItem> get _byId => {for (final i in closet) i.id: i};

  /// Wearable = not in laundry and matches the occasion (or has no occasion
  /// restriction that excludes it).
  List<ClothingItem> _wearable(Category cat) => closet
      .where((i) =>
          i.category == cat &&
          !i.inLaundry &&
          (i.occasions.isEmpty || i.occasions.contains(occasion)))
      .toList();

  // ---------------- jacket verdict ----------------

  JacketVerdict jacketVerdict(WeatherSnapshot w) {
    final jackets = _wearable(Category.jacket);
    final target = model.targetWarmth(w, _byId);
    final rainThreshold = model.waterproofRainThreshold(_byId);
    final windSens = model.windSensitivity();
    final needsRain = w.rainProb >= rainThreshold || w.rainMm >= 1.0;
    final windy = w.windKmh * windSens >= 28;
    final coolEnough = target >= 7.0; // roughly: below ~18C feels-like

    if (jackets.isEmpty) {
      return const JacketVerdict(false, null,
          'No jackets in your closet yet — add your outerwear to get jacket advice.');
    }
    if (!needsRain && !windy && !coolEnough) {
      return JacketVerdict(false, null,
          'No jacket needed — ${w.feelsLikeC.round()}°C feels-like, low rain risk and calm wind.');
    }

    // Score each jacket for today's conditions.
    ClothingItem best = jackets.first;
    double bestScore = -1e9;
    for (final j in jackets) {
      var score = 0.0;
      // Warmth fit: jacket should cover the gap between base layers and target.
      final desiredJacketWarmth = ((target - 5.0) / 2.0).clamp(1.0, 5.0);
      score -= (j.warmth - desiredJacketWarmth).abs() * 2.0;
      if (needsRain) score += j.waterproof ? 6.0 : -4.0;
      if (windy && !needsRain) score += (j.warmth >= 2 ? 1.0 : 0.0);
      score += model.itemPreference(j.id, w) * 3.0; // learned taste
      if (score > bestScore) {
        bestScore = score;
        best = j;
      }
    }

    final why = <String>[];
    why.add('${w.feelsLikeC.round()}°C feels-like');
    if (needsRain) why.add('${w.rainProb.round()}% rain chance');
    if (windy) why.add('${w.windKmh.round()} km/h wind');
    final tail = needsRain && best.waterproof
        ? ' — it\'s waterproof'
        : (coolEnough ? ' — matches the warmth you like on days like this' : '');
    return JacketVerdict(
        true, best, 'Take your ${best.name}: ${why.join(', ')}$tail.');
  }

  // ---------------- daily deck ----------------

  /// Build ~[count] meaningfully different outfits near the learned warmth
  /// target, favoring items/pairs liked in similar weather.
  List<OutfitRec> buildDeck(WeatherSnapshot w, {int count = 5}) {
    final target = model.targetWarmth(w, _byId);
    final rainThreshold = model.waterproofRainThreshold(_byId);
    final needsRain = w.rainProb >= rainThreshold || w.rainMm >= 1.0;

    final tops = _wearable(Category.top);
    final bottoms = _wearable(Category.bottom);
    final dresses = _wearable(Category.dress);
    final shoes = _wearable(Category.shoes);
    final jackets = _wearable(Category.jacket);
    final accessories = _wearable(Category.accessory);

    // Generate a large candidate pool, score, then pick diverse top picks.
    final candidates = <OutfitRec>[];
    void addCandidate(List<ClothingItem> base) {
      final items = [...base];
      var warmth = items.fold(0.0, (s, i) => s + i.warmth);

      // Layer outerwear if we're short on warmth or rain demands it.
      if ((warmth < target - 1.5 || needsRain) && jackets.isNotEmpty) {
        final sorted = [...jackets]..sort((a, b) {
            double sc(ClothingItem j) {
              var s = -(warmth + j.warmth - target).abs();
              if (needsRain) s += j.waterproof ? 4 : -3;
              s += model.itemPreference(j.id, w) * 2;
              return s;
            }
            return sc(b).compareTo(sc(a));
          });
        items.add(sorted.first);
        warmth += sorted.first.warmth;
      }

      // Cold-weather accessories if still short.
      if (warmth < target - 1.0 && accessories.isNotEmpty) {
        final warmAcc = [...accessories]
          ..sort((a, b) => b.warmth.compareTo(a.warmth));
        if (warmAcc.first.warmth >= 3) {
          items.add(warmAcc.first);
          warmth += warmAcc.first.warmth;
        }
      }
      // Umbrella-style accessory on rainy days.
      if (needsRain) {
        final rainAcc = accessories.where((a) => a.waterproof).toList();
        if (rainAcc.isNotEmpty && !items.contains(rainAcc.first)) {
          items.add(rainAcc.first);
        }
      }

      candidates.add(OutfitRec(items, warmth, _reasonFor(items, warmth, w, target)));
    }

    // Top+bottom combos.
    for (final t in tops) {
      for (final b in bottoms) {
        for (final s in shoes.isEmpty ? <ClothingItem?>[null] : shoes) {
          final base = [t, b, if (s != null) s];
          addCandidate(base);
        }
      }
    }
    // Dress combos.
    for (final d in dresses) {
      for (final s in shoes.isEmpty ? <ClothingItem?>[null] : shoes) {
        addCandidate([d, if (s != null) s]);
      }
    }

    if (candidates.isEmpty) return [];

    // Score candidates.
    double score(OutfitRec o) {
      var s = 0.0;
      s -= (o.totalWarmth - target).abs() * 2.0; // warmth fit dominates
      for (final i in o.items) {
        s += model.itemPreference(i.id, w) * 2.0; // learned item taste
        s -= i.timesWorn > 0 ? 0.0 : -0.2; // slight boost for unworn items
      }
      // Learned pair affinity across the outfit.
      for (var a = 0; a < o.items.length; a++) {
        for (var b = a + 1; b < o.items.length; b++) {
          s += model.pairAffinity(o.items[a].id, o.items[b].id, w) * 1.0;
        }
      }
      if (needsRain) {
        final protected = o.items.any((i) => i.waterproof);
        s += protected ? 2.0 : -3.0;
      }
      s += _rng.nextDouble() * 0.6; // tie-break jitter for variety
      return s;
    }

    candidates.sort((a, b) => score(b).compareTo(score(a)));

    // Greedy diverse selection: each pick must differ from previous picks
    // in at least 2 items so the deck isn't 5 near-clones.
    final deck = <OutfitRec>[];
    for (final c in candidates) {
      final distinct = deck.every((d) {
        final overlap =
            c.itemIds.toSet().intersection(d.itemIds.toSet()).length;
        final maxLen = max(c.items.length, d.items.length);
        return maxLen - overlap >= 2;
      });
      if (distinct) deck.add(c);
      if (deck.length >= count) break;
    }
    // Backfill if the closet is too small for full diversity.
    for (final c in candidates) {
      if (deck.length >= count) break;
      if (!deck.contains(c)) deck.add(c);
    }
    return deck;
  }

  String _reasonFor(List<ClothingItem> items, double warmth,
      WeatherSnapshot w, double target) {
    final bits = <String>[];
    final diff = (warmth - target).abs();
    if (diff <= 1.2) {
      bits.add('warmth matches your comfort level for ${w.feelsLikeC.round()}°C feels-like');
    } else if (warmth > target) {
      bits.add('runs slightly warm for today');
    } else {
      bits.add('runs slightly light for today');
    }
    if (items.any((i) => i.waterproof) && w.rainProb > 30) {
      bits.add('rain-ready (${w.rainProb.round()}% chance)');
    }
    final liked = items
        .where((i) => model.itemPreference(i.id, w) > 0.3)
        .map((i) => i.name)
        .toList();
    if (liked.isNotEmpty) {
      bits.add('you\'ve liked ${liked.first} on similar days');
    }
    final s = bits.join(' · ');
    return s[0].toUpperCase() + s.substring(1);
  }
}
