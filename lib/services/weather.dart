import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models.dart';

class Place {
  final String name;
  final double lat;
  final double lon;
  const Place(this.name, this.lat, this.lon);

  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lon': lon};
  factory Place.fromJson(Map<String, dynamic> j) => Place(
      j['name'] as String, (j['lat'] as num).toDouble(), (j['lon'] as num).toDouble());
}

/// Hourly slice used by the Today screen ("cold morning, warm afternoon").
class HourlyPoint {
  final DateTime time;
  final double tempC;
  final double rainProb;
  const HourlyPoint(this.time, this.tempC, this.rainProb);
}

class WeatherResult {
  final WeatherSnapshot today;
  final List<HourlyPoint> hourly;
  final String placeName;
  final bool fromCache;
  const WeatherResult(this.today, this.hourly, this.placeName,
      {this.fromCache = false});
}

/// Open-Meteo client (free, no API key) with offline caching.
class WeatherService {
  static const _cacheKey = 'weather_cache_v1';
  static const _placeKey = 'manual_place_v1';

  /// Resolve a city name to coordinates via Open-Meteo's geocoding API.
  static Future<List<Place>> searchCity(String query) async {
    final uri = Uri.parse(
        'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(query)}&count=5&language=en&format=json');
    final res = await http.get(uri).timeout(const Duration(seconds: 15));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final results = (body['results'] as List?) ?? [];
    return results.map((r) {
      final m = r as Map<String, dynamic>;
      final parts = [m['name'], m['admin1'], m['country']]
          .whereType<String>()
          .join(', ');
      return Place(parts, (m['latitude'] as num).toDouble(),
          (m['longitude'] as num).toDouble());
    }).toList();
  }

  static Future<void> saveManualPlace(Place? place) async {
    final prefs = await SharedPreferences.getInstance();
    if (place == null) {
      await prefs.remove(_placeKey);
    } else {
      await prefs.setString(_placeKey, jsonEncode(place.toJson()));
    }
  }

  static Future<Place?> manualPlace() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_placeKey);
    if (raw == null) return null;
    return Place.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  /// Device location if permitted, else null (caller falls back to manual city).
  static Future<Place?> deviceLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
          locationSettings:
              const LocationSettings(accuracy: LocationAccuracy.low))
          .timeout(const Duration(seconds: 20));
      return Place('Current location', pos.latitude, pos.longitude);
    } catch (_) {
      return null;
    }
  }

  /// Fetch today's weather; falls back to the last cached result offline.
  static Future<WeatherResult?> fetchToday() async {
    // Manual place takes priority if the user configured one.
    final place = await manualPlace() ?? await deviceLocation();
    if (place == null) return _fromCache();
    try {
      final result = await _fetch(place, DateTime.now(), DateTime.now());
      final snapshot = result.$1.first;
      final hourly = result.$2;
      final wr = WeatherResult(snapshot, hourly, place.name);
      await _saveCache(wr);
      // Feed the background rain-check: last coords + today's morning
      // baseline (first successful fetch of the day wins).
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_coords', '${place.lat},${place.lon}');
      final dateKey = snapshot.date.toIso8601String().split('T').first;
      if (!prefs.containsKey('morning_rain_$dateKey')) {
        await prefs.setDouble('morning_rain_$dateKey', snapshot.rainProb);
      }
      return wr;
    } catch (_) {
      return _fromCache();
    }
  }

  /// Daily snapshots for a date range (used by Trip/Packing mode).
  static Future<List<WeatherSnapshot>> fetchRange(
      Place place, DateTime start, DateTime end) async {
    final result = await _fetch(place, start, end);
    return result.$1;
  }

  static Future<(List<WeatherSnapshot>, List<HourlyPoint>)> _fetch(
      Place place, DateTime start, DateTime end) async {
    String d(DateTime t) =>
        '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    final uri = Uri.parse('https://api.open-meteo.com/v1/forecast'
        '?latitude=${place.lat}&longitude=${place.lon}'
        '&daily=temperature_2m_max,temperature_2m_min,apparent_temperature_max,apparent_temperature_min,'
        'precipitation_probability_max,precipitation_sum,wind_speed_10m_max,wind_gusts_10m_max,'
        'uv_index_max,weather_code,relative_humidity_2m_mean,cloud_cover_mean'
        '&hourly=temperature_2m,precipitation_probability'
        '&timezone=auto&start_date=${d(start)}&end_date=${d(end)}');
    final res = await http.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw Exception('Open-Meteo error ${res.statusCode}');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final daily = body['daily'] as Map<String, dynamic>;

    List<double> nums(String key) => ((daily[key] as List?) ?? [])
        .map((e) => e == null ? 0.0 : (e as num).toDouble())
        .toList();

    final dates = (daily['time'] as List).cast<String>();
    final tMax = nums('temperature_2m_max');
    final tMin = nums('temperature_2m_min');
    final aMax = nums('apparent_temperature_max');
    final aMin = nums('apparent_temperature_min');
    final rainP = nums('precipitation_probability_max');
    final rainMm = nums('precipitation_sum');
    final wind = nums('wind_speed_10m_max');
    final gust = nums('wind_gusts_10m_max');
    final uv = nums('uv_index_max');
    final hum = nums('relative_humidity_2m_mean');
    final cloud = nums('cloud_cover_mean');
    final codes = ((daily['weather_code'] as List?) ?? [])
        .map((e) => e == null ? 0 : (e as num).toInt())
        .toList();

    final snapshots = <WeatherSnapshot>[];
    for (var i = 0; i < dates.length; i++) {
      snapshots.add(WeatherSnapshot(
        date: DateTime.parse(dates[i]),
        tempC: (tMax[i] + tMin[i]) / 2,
        feelsLikeC: (aMax[i] + aMin[i]) / 2,
        tempMinC: tMin[i],
        tempMaxC: tMax[i],
        humidity: i < hum.length ? hum[i] : 50,
        rainProb: i < rainP.length ? rainP[i] : 0,
        rainMm: i < rainMm.length ? rainMm[i] : 0,
        windKmh: i < wind.length ? wind[i] : 0,
        gustKmh: i < gust.length ? gust[i] : 0,
        cloudCover: i < cloud.length ? cloud[i] : 0,
        uvIndex: i < uv.length ? uv[i] : 0,
        weatherCode: i < codes.length ? codes[i] : 0,
      ));
    }

    final hourly = <HourlyPoint>[];
    final h = body['hourly'] as Map<String, dynamic>?;
    if (h != null) {
      final times = (h['time'] as List).cast<String>();
      final temps = ((h['temperature_2m'] as List?) ?? [])
          .map((e) => e == null ? 0.0 : (e as num).toDouble())
          .toList();
      final probs = ((h['precipitation_probability'] as List?) ?? [])
          .map((e) => e == null ? 0.0 : (e as num).toDouble())
          .toList();
      final todayKey = d(DateTime.now());
      for (var i = 0; i < times.length; i++) {
        if (!times[i].startsWith(todayKey)) continue;
        hourly.add(HourlyPoint(
          DateTime.parse(times[i]),
          i < temps.length ? temps[i] : 0,
          i < probs.length ? probs[i] : 0,
        ));
      }
    }
    return (snapshots, hourly);
  }

  static Future<void> _saveCache(WeatherResult wr) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _cacheKey,
        jsonEncode({
          'today': wr.today.toJson(),
          'place': wr.placeName,
          'hourly': wr.hourly
              .map((h) => {
                    't': h.time.toIso8601String(),
                    'temp': h.tempC,
                    'rain': h.rainProb
                  })
              .toList(),
        }));
  }

  static Future<WeatherResult?> _fromCache() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final hourly = ((j['hourly'] as List?) ?? [])
          .map((e) => HourlyPoint(
                DateTime.parse(e['t'] as String),
                (e['temp'] as num).toDouble(),
                (e['rain'] as num).toDouble(),
              ))
          .toList();
      return WeatherResult(
        WeatherSnapshot.fromJson(j['today'] as Map<String, dynamic>),
        hourly,
        j['place'] as String? ?? 'Cached location',
        fromCache: true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Human-readable description for a WMO weather code.
  static String describeCode(int code) => switch (code) {
        0 => 'Clear sky',
        1 || 2 => 'Partly cloudy',
        3 => 'Overcast',
        45 || 48 => 'Foggy',
        51 || 53 || 55 => 'Drizzle',
        61 || 63 || 65 => 'Rain',
        66 || 67 => 'Freezing rain',
        71 || 73 || 75 || 77 => 'Snow',
        80 || 81 || 82 => 'Rain showers',
        85 || 86 => 'Snow showers',
        95 || 96 || 99 => 'Thunderstorm',
        _ => 'Mixed',
      };

  static String iconForCode(int code) => switch (code) {
        0 => '☀️',
        1 || 2 => '⛅',
        3 => '☁️',
        45 || 48 => '🌫️',
        51 || 53 || 55 || 61 || 63 || 65 || 80 || 81 || 82 => '🌧️',
        66 || 67 || 71 || 73 || 75 || 77 || 85 || 86 => '🌨️',
        95 || 96 || 99 => '⛈️',
        _ => '🌤️',
      };
}
