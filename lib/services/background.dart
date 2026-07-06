import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

/// Background rain-change alerts.
///
/// Every ~3h (daytime only), re-fetch today's rain probability for the last
/// known coordinates. If it jumped well past what the morning forecast said,
/// nudge the user to grab their waterproof. Best-effort by nature: MIUI may
/// throttle background work — the Settings screen documents the fix.
const rainCheckTask = 'closetcast.rainCheck';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await runRainCheck();
    } catch (_) {
      // Never crash the background isolate.
    }
    return true;
  });
}

Future<void> registerBackgroundTasks() async {
  try {
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      'closetcast-rain-check',
      rainCheckTask,
      frequency: const Duration(hours: 3),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (_) {
    // Background scheduling is optional — the app works fine without it.
  }
}

Future<void> runRainCheck() async {
  final now = DateTime.now();
  if (now.hour < 8 || now.hour > 19) return; // daytime only

  final prefs = await SharedPreferences.getInstance();
  final coords = prefs.getString('last_coords');
  if (coords == null) return;
  final parts = coords.split(',');
  final lat = double.tryParse(parts[0]);
  final lon = double.tryParse(parts[1]);
  if (lat == null || lon == null) return;

  final dateKey =
      '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  final morning = prefs.getDouble('morning_rain_$dateKey');
  if (morning == null) return; // no baseline yet today
  if (prefs.getBool('rain_alerted_$dateKey') ?? false) return; // once per day

  final uri = Uri.parse('https://api.open-meteo.com/v1/forecast'
      '?latitude=$lat&longitude=$lon'
      '&daily=precipitation_probability_max&timezone=auto'
      '&start_date=$dateKey&end_date=$dateKey');
  final res = await http.get(uri).timeout(const Duration(seconds: 15));
  if (res.statusCode != 200) return;
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  final probs = (body['daily']?['precipitation_probability_max'] as List?);
  if (probs == null || probs.isEmpty || probs.first == null) return;
  final current = (probs.first as num).toDouble();

  // Alert when the forecast worsened meaningfully vs. this morning.
  if (current >= 50 && current - morning >= 25) {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await plugin.show(
      3,
      'Rain risk jumped to ${current.round()}% ☔',
      'The forecast changed since this morning (was ${morning.round()}%). '
          'Grab your waterproof if you\'re heading out.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'closetcast_alerts',
          'Weather alerts',
          channelDescription: 'Forecast-change warnings',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
    await prefs.setBool('rain_alerted_$dateKey', true);
  }
}
