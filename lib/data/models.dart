import 'dart:convert';

/// Clothing categories. `jacket` doubles as all outerwear.
enum Category { top, bottom, dress, jacket, shoes, accessory }

extension CategoryX on Category {
  String get label => switch (this) {
        Category.top => 'Top',
        Category.bottom => 'Bottom',
        Category.dress => 'Dress',
        Category.jacket => 'Jacket / Outerwear',
        Category.shoes => 'Shoes',
        Category.accessory => 'Accessory',
      };
}

const occasionTags = ['casual', 'work', 'gym', 'going-out', 'formal'];

class ClothingItem {
  final String id;
  String name;
  Category category;

  /// 1 (very light) .. 5 (very warm)
  int warmth;
  bool waterproof;

  /// Hex color like 0xFF2196F3 for the swatch; null if unknown.
  int? colorValue;
  List<String> tags;
  List<String> occasions;

  /// Absolute path to a locally stored photo; null for seeded items.
  String? photoPath;
  bool inLaundry;
  int timesWorn;

  /// Wears since the item last went through the laundry — powers the
  /// "toss it in the wash?" nudge.
  int wornSinceWash;
  String? notes;

  /// True for the starter-wardrobe samples so the UI can mark them.
  bool isSample;

  ClothingItem({
    required this.id,
    required this.name,
    required this.category,
    this.warmth = 2,
    this.waterproof = false,
    this.colorValue,
    List<String>? tags,
    List<String>? occasions,
    this.photoPath,
    this.inLaundry = false,
    this.timesWorn = 0,
    this.wornSinceWash = 0,
    this.notes,
    this.isSample = false,
  })  : tags = tags ?? [],
        occasions = occasions ?? ['casual'];

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'category': category.name,
        'warmth': warmth,
        'waterproof': waterproof ? 1 : 0,
        'colorValue': colorValue,
        'tags': jsonEncode(tags),
        'occasions': jsonEncode(occasions),
        'photoPath': photoPath,
        'inLaundry': inLaundry ? 1 : 0,
        'timesWorn': timesWorn,
        'wornSinceWash': wornSinceWash,
        'notes': notes,
        'isSample': isSample ? 1 : 0,
      };

  factory ClothingItem.fromMap(Map<String, dynamic> m) => ClothingItem(
        id: m['id'] as String,
        name: m['name'] as String,
        category: Category.values.byName(m['category'] as String),
        warmth: m['warmth'] as int,
        waterproof: (m['waterproof'] as int) == 1,
        colorValue: m['colorValue'] as int?,
        tags: (jsonDecode(m['tags'] as String) as List).cast<String>(),
        occasions: (jsonDecode(m['occasions'] as String) as List).cast<String>(),
        photoPath: m['photoPath'] as String?,
        inLaundry: (m['inLaundry'] as int) == 1,
        timesWorn: m['timesWorn'] as int,
        // Null-safe: absent in v1 JSON backups.
        wornSinceWash: (m['wornSinceWash'] as int?) ?? 0,
        notes: m['notes'] as String?,
        isSample: (m['isSample'] as int) == 1,
      );
}

/// A day's weather, flattened to the features the learning engine uses.
class WeatherSnapshot {
  final DateTime date;
  final double tempC; // daytime representative temperature
  final double feelsLikeC;
  final double tempMinC;
  final double tempMaxC;
  final double humidity; // 0..100 (%)
  final double rainProb; // 0..100 (%)
  final double rainMm; // expected precipitation amount (mm)
  final double windKmh;
  final double gustKmh;
  final double cloudCover; // 0..100 (%)
  final double uvIndex;
  final int weatherCode; // WMO code from Open-Meteo, for the icon

  const WeatherSnapshot({
    required this.date,
    required this.tempC,
    required this.feelsLikeC,
    required this.tempMinC,
    required this.tempMaxC,
    required this.humidity,
    required this.rainProb,
    required this.rainMm,
    required this.windKmh,
    required this.gustKmh,
    required this.cloudCover,
    required this.uvIndex,
    required this.weatherCode,
  });

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'tempC': tempC,
        'feelsLikeC': feelsLikeC,
        'tempMinC': tempMinC,
        'tempMaxC': tempMaxC,
        'humidity': humidity,
        'rainProb': rainProb,
        'rainMm': rainMm,
        'windKmh': windKmh,
        'gustKmh': gustKmh,
        'cloudCover': cloudCover,
        'uvIndex': uvIndex,
        'weatherCode': weatherCode,
      };

  factory WeatherSnapshot.fromJson(Map<String, dynamic> j) => WeatherSnapshot(
        date: DateTime.parse(j['date'] as String),
        tempC: (j['tempC'] as num).toDouble(),
        feelsLikeC: (j['feelsLikeC'] as num).toDouble(),
        tempMinC: (j['tempMinC'] as num).toDouble(),
        tempMaxC: (j['tempMaxC'] as num).toDouble(),
        humidity: (j['humidity'] as num).toDouble(),
        rainProb: (j['rainProb'] as num).toDouble(),
        rainMm: (j['rainMm'] as num).toDouble(),
        windKmh: (j['windKmh'] as num).toDouble(),
        gustKmh: (j['gustKmh'] as num).toDouble(),
        cloudCover: (j['cloudCover'] as num).toDouble(),
        uvIndex: (j['uvIndex'] as num).toDouble(),
        weatherCode: (j['weatherCode'] as num).toInt(),
      );
}

/// Comfort feedback from the end-of-day check-in.
/// comfort: 1 = way too cold, 2 = a bit cold, 3 = just right,
///          4 = a bit warm, 5 = way too warm.
class WearLog {
  final String id;
  final String dateKey; // yyyy-MM-dd
  final WeatherSnapshot weather;
  final List<String> itemIds;
  final int comfort;
  final bool gotRainedOn;
  final bool windWasIssue;
  final bool jacketUnnecessary;
  final bool neededMoreLayers;

  const WearLog({
    required this.id,
    required this.dateKey,
    required this.weather,
    required this.itemIds,
    required this.comfort,
    this.gotRainedOn = false,
    this.windWasIssue = false,
    this.jacketUnnecessary = false,
    this.neededMoreLayers = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'dateKey': dateKey,
        'weather': jsonEncode(weather.toJson()),
        'itemIds': jsonEncode(itemIds),
        'comfort': comfort,
        'gotRainedOn': gotRainedOn ? 1 : 0,
        'windWasIssue': windWasIssue ? 1 : 0,
        'jacketUnnecessary': jacketUnnecessary ? 1 : 0,
        'neededMoreLayers': neededMoreLayers ? 1 : 0,
      };

  factory WearLog.fromMap(Map<String, dynamic> m) => WearLog(
        id: m['id'] as String,
        dateKey: m['dateKey'] as String,
        weather: WeatherSnapshot.fromJson(
            jsonDecode(m['weather'] as String) as Map<String, dynamic>),
        itemIds: (jsonDecode(m['itemIds'] as String) as List).cast<String>(),
        comfort: m['comfort'] as int,
        gotRainedOn: (m['gotRainedOn'] as int) == 1,
        windWasIssue: (m['windWasIssue'] as int) == 1,
        jacketUnnecessary: (m['jacketUnnecessary'] as int) == 1,
        neededMoreLayers: (m['neededMoreLayers'] as int) == 1,
      );
}

/// A worn outfit captured as a photo — the "fits" gallery. Saved fits count
/// as strong positive signals for the recommendation engine.
class SavedFit {
  final String id;
  final String dateKey;
  final String photoPath;
  final List<String> itemIds;
  final WeatherSnapshot weather;

  const SavedFit({
    required this.id,
    required this.dateKey,
    required this.photoPath,
    required this.itemIds,
    required this.weather,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'dateKey': dateKey,
        'photoPath': photoPath,
        'itemIds': jsonEncode(itemIds),
        'weather': jsonEncode(weather.toJson()),
      };

  factory SavedFit.fromMap(Map<String, dynamic> m) => SavedFit(
        id: m['id'] as String,
        dateKey: m['dateKey'] as String,
        photoPath: m['photoPath'] as String,
        itemIds: (jsonDecode(m['itemIds'] as String) as List).cast<String>(),
        weather: WeatherSnapshot.fromJson(
            jsonDecode(m['weather'] as String) as Map<String, dynamic>),
      );
}

/// One swipe on a recommended outfit card.
class SwipeLog {
  final String id;
  final String dateKey;
  final WeatherSnapshot weather;
  final List<String> itemIds;
  final double outfitWarmth; // total warmth score of the card
  final bool liked;

  const SwipeLog({
    required this.id,
    required this.dateKey,
    required this.weather,
    required this.itemIds,
    required this.outfitWarmth,
    required this.liked,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'dateKey': dateKey,
        'weather': jsonEncode(weather.toJson()),
        'itemIds': jsonEncode(itemIds),
        'outfitWarmth': outfitWarmth,
        'liked': liked ? 1 : 0,
      };

  factory SwipeLog.fromMap(Map<String, dynamic> m) => SwipeLog(
        id: m['id'] as String,
        dateKey: m['dateKey'] as String,
        weather: WeatherSnapshot.fromJson(
            jsonDecode(m['weather'] as String) as Map<String, dynamic>),
        itemIds: (jsonDecode(m['itemIds'] as String) as List).cast<String>(),
        outfitWarmth: (m['outfitWarmth'] as num).toDouble(),
        liked: (m['liked'] as int) == 1,
      );
}
