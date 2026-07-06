import 'dart:math';

import '../data/models.dart';

/// ============================================================
/// ClosetCast learning engine
/// ============================================================
/// Designed to be useful from day one and to improve with every
/// single piece of feedback. Two signals train it:
///
///   1. SWIPES on the daily outfit deck (like / dislike)
///      -> teaches which item combos + warmth levels the user
///         *likes* in given weather.
///   2. COMFORT feedback from the evening check-in
///      (too cold ... just right ... too warm + flags)
///      -> teaches the user's personal thermal response, e.g.
///         "wind makes me feel colder than the forecast says".
///
/// Core method: weighted k-nearest-neighbours over past logs in
/// weather-feature space, blended with transparent heuristics that
/// dominate while data is scarce and fade as history accumulates.
/// ============================================================

class WeatherFeatures {
  final List<double> v;
  const WeatherFeatures(this.v);

  /// Normalize a snapshot into a comparable feature vector.
  /// Ranges chosen so one unit of distance ≈ "noticeably different day".
  factory WeatherFeatures.from(WeatherSnapshot w) => WeatherFeatures([
        w.feelsLikeC / 10.0, //   -20..40C -> -2..4 (temp dominates distance)
        w.humidity / 100.0, //     0..1
        w.rainProb / 100.0, //     0..1
        min(w.rainMm, 20) / 20.0, // clamp cloudbursts
        min(w.windKmh, 60) / 60.0,
        w.uvIndex / 11.0,
        w.cloudCover / 100.0,
      ]);

  double distanceTo(WeatherFeatures other) {
    var s = 0.0;
    for (var i = 0; i < v.length; i++) {
      final d = v[i] - other.v[i];
      s += d * d;
    }
    return sqrt(s);
  }
}

/// One neighbour found by kNN, with its similarity weight.
class _Neighbour<T> {
  final T log;
  final double weight;
  const _Neighbour(this.log, this.weight);
}

class ComfortModel {
  final List<WearLog> wearLogs;
  final List<SwipeLog> swipeLogs;

  /// Saved fits (photo-logged outfits) count as strong likes: each is added
  /// as two pseudo-swipes, doubling its weight vs. a normal right-swipe —
  /// actually wearing something is a stronger signal than liking a card.
  ComfortModel({
    required this.wearLogs,
    required List<SwipeLog> swipeLogs,
    List<SavedFit> fits = const [],
  }) : swipeLogs = [
          ...swipeLogs,
          for (final f in fits)
            for (var i = 0; i < 2; i++)
              SwipeLog(
                id: 'fit-$i-${f.id}',
                dateKey: f.dateKey,
                weather: f.weather,
                itemIds: f.itemIds,
                outfitWarmth: 0,
                liked: true,
              ),
        ];

  // ---------- similarity weighting ----------

  /// Weight = weather similarity x recency. Recent, similar days count most.
  static double _weight(WeatherFeatures today, WeatherFeatures past,
      DateTime pastDate) {
    final simW = 1.0 / (0.1 + today.distanceTo(past)); // similar -> big
    final ageDays = DateTime.now().difference(pastDate).inDays;
    final recencyW = exp(-ageDays / 120.0); // half-life ~ 3 months
    return simW * recencyW;
  }

  List<_Neighbour<WearLog>> _wearNeighbours(WeatherSnapshot today, {int k = 12}) {
    final tf = WeatherFeatures.from(today);
    final list = wearLogs
        .map((l) => _Neighbour(
            l, _weight(tf, WeatherFeatures.from(l.weather), l.weather.date)))
        .toList()
      ..sort((a, b) => b.weight.compareTo(a.weight));
    return list.take(k).toList();
  }

  List<_Neighbour<SwipeLog>> _swipeNeighbours(WeatherSnapshot today,
      {int k = 30}) {
    final tf = WeatherFeatures.from(today);
    final list = swipeLogs
        .map((l) => _Neighbour(
            l, _weight(tf, WeatherFeatures.from(l.weather), l.weather.date)))
        .toList()
      ..sort((a, b) => b.weight.compareTo(a.weight));
    return list.take(k).toList();
  }

  // ---------- heuristic cold-start baseline ----------

  /// Transparent default: map feels-like temperature to a target total
  /// outfit warmth (top+bottom+outerwear+shoes+accessories, each 1-5).
  /// ~28C -> light summer clothes (~4), ~0C -> full winter stack (~14).
  static double heuristicTargetWarmth(WeatherSnapshot w) {
    var feels = w.feelsLikeC;
    // Wind chill / damp-cold heuristics applied to the *baseline* too.
    if (w.windKmh > 25) feels -= 2;
    if (w.humidity > 80 && w.tempC < 15) feels -= 1;
    // Linear map: 30C -> 3.5 warmth, 0C -> 13.5 warmth.
    final t = (30 - feels).clamp(0, 34).toDouble();
    return 3.5 + t / 3.0;
  }

  // ---------- learned personal adjustments ----------

  /// Personal comfort offset learned from evening check-ins.
  ///
  /// Update rule (explicit): for each similar past day, comfort feedback
  /// maps to a warmth correction:
  ///   1 (way too cold)  -> that day's outfit was ~2 warmth short
  ///   2 (a bit cold)    -> ~1 short
  ///   3 (just right)    ->  0
  ///   4 (a bit warm)    -> ~1 over
  ///   5 (way too warm)  -> ~2 over
  /// "needed more layers" adds +0.5, "jacket unnecessary" adds -0.5.
  /// The correction is the weighted mean over the kNN neighbours, so one
  /// bad day nudges the model; repeated feedback in similar weather moves it.
  double learnedWarmthCorrection(WeatherSnapshot today,
      Map<String, ClothingItem> closet) {
    final nbrs = _wearNeighbours(today);
    if (nbrs.isEmpty) return 0;
    var num = 0.0, den = 0.0;
    for (final n in nbrs) {
      var corr = (3 - n.log.comfort) * 1.0; // cold -> positive correction
      if (n.log.neededMoreLayers) corr += 0.5;
      if (n.log.jacketUnnecessary) corr -= 0.5;
      num += corr * n.weight;
      den += n.weight;
    }
    return den == 0 ? 0 : num / den;
  }

  /// Blend: heuristic baseline + learned correction, with the correction
  /// trusted more as evidence (total neighbour weight) accumulates.
  double targetWarmth(WeatherSnapshot today, Map<String, ClothingItem> closet) {
    final base = heuristicTargetWarmth(today);
    final corr = learnedWarmthCorrection(today, closet);
    final evidence = min(wearLogs.length / 10.0, 1.0); // full trust at ~10 logs
    return (base + corr * evidence).clamp(3.0, 16.0);
  }

  /// Rain threshold for recommending waterproof outerwear.
  ///
  /// Update rule (explicit): baseline is 45% rain probability (or >1mm
  /// expected). Every "got rained on" log *lowers* the threshold toward that
  /// day's rain probability (become more cautious); every dry day where a
  /// waterproof was worn but rain never came nudges it back up.
  double waterproofRainThreshold(Map<String, ClothingItem> closet) {
    var threshold = 45.0;
    // Chronological order so later feedback refines earlier shifts.
    final logs = [...wearLogs]
      ..sort((a, b) => a.dateKey.compareTo(b.dateKey));
    for (final l in logs) {
      if (l.gotRainedOn) {
        // Got caught in the rain: next time recommend waterproof at this
        // probability. Move 50% of the way toward (prob - 10).
        final target = max(l.weather.rainProb - 10, 10);
        threshold = threshold + (target - threshold) * 0.5;
      } else {
        final woreWaterproof = l.itemIds
            .map((id) => closet[id])
            .whereType<ClothingItem>()
            .any((i) => i.category == Category.jacket && i.waterproof);
        if (woreWaterproof && l.weather.rainMm < 0.5 && l.weather.rainProb < threshold) {
          threshold = min(threshold + 3, 70); // small relax step
        }
      }
    }
    return threshold.clamp(15.0, 70.0);
  }

  /// Wind sensitivity: if past windy days skewed cold, the user feels wind
  /// strongly -> recommend windproof layers earlier.
  double windSensitivity() {
    final windy = wearLogs.where((l) => l.weather.windKmh > 20).toList();
    if (windy.isEmpty) return 1.0;
    final avgComfort =
        windy.map((l) => l.comfort).reduce((a, b) => a + b) / windy.length;
    final flagged =
        windy.where((l) => l.windWasIssue).length / windy.length;
    // <3 comfort on windy days or frequent wind complaints => sensitive.
    var s = 1.0;
    if (avgComfort < 3.0) s += (3.0 - avgComfort) * 0.5;
    s += flagged * 0.5;
    return s.clamp(0.5, 2.5);
  }

  // ---------- item / combo preference from swipes ----------

  /// Preference score for an item in today's weather, from swipe history.
  /// Each swipe distributes its (dis)like over the items on the card,
  /// weighted by weather similarity and recency. Range roughly -1..+1.
  double itemPreference(String itemId, WeatherSnapshot today) {
    final nbrs = _swipeNeighbours(today);
    var num = 0.0, den = 0.0;
    for (final n in nbrs) {
      if (!n.log.itemIds.contains(itemId)) continue;
      num += (n.log.liked ? 1.0 : -1.0) * n.weight;
      den += n.weight;
    }
    if (den == 0) return 0;
    return num / den;
  }

  /// Pair affinity: how often two items appeared together on LIKED cards.
  double pairAffinity(String a, String b, WeatherSnapshot today) {
    final nbrs = _swipeNeighbours(today);
    var num = 0.0, den = 0.0;
    for (final n in nbrs) {
      final has = n.log.itemIds.contains(a) && n.log.itemIds.contains(b);
      if (!has) continue;
      num += (n.log.liked ? 1.0 : -1.0) * n.weight;
      den += n.weight;
    }
    if (den == 0) return 0;
    return num / den;
  }

  /// Number of past days with similar weather — powers the confidence line.
  int similarDayCount(WeatherSnapshot today) {
    final tf = WeatherFeatures.from(today);
    var count = 0;
    final seen = <String>{};
    for (final l in [...wearLogs.map((w) => (w.dateKey, w.weather))]) {
      if (seen.contains(l.$1)) continue;
      if (tf.distanceTo(WeatherFeatures.from(l.$2)) < 0.6) {
        seen.add(l.$1);
        count++;
      }
    }
    for (final l in swipeLogs) {
      if (seen.contains(l.dateKey)) continue;
      if (tf.distanceTo(WeatherFeatures.from(l.weather)) < 0.6) {
        seen.add(l.dateKey);
        count++;
      }
    }
    return count;
  }

  /// 0..1 confidence indicator that grows with collected data.
  double confidence(WeatherSnapshot today) {
    final total = wearLogs.length + swipeLogs.length / 5.0;
    final similar = similarDayCount(today);
    return min(1.0, 0.15 + total / 60.0 + similar / 12.0);
  }
}
