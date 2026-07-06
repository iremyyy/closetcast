import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Morning ("what to wear") and evening ("what did you wear?") reminders.
///
/// NOTE for Xiaomi (MIUI / HyperOS): scheduled notifications are unreliable
/// unless the user enables Autostart for the app and sets battery saver to
/// "No restrictions". The Settings screen shows a hint about this.
class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static const morningId = 1;
  static const eveningId = 2;

  static const _morningKey = 'notif_morning'; // "HH:mm"
  static const _eveningKey = 'notif_evening';

  static Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      // Plugin-free timezone detection: pick a tz location whose current
      // UTC offset matches the device's. Good enough for daily wall-clock
      // reminders (offset is re-checked every app launch, so DST shifts
      // self-correct within a day).
      final offset = DateTime.now().timeZoneOffset;
      for (final loc in tz.timeZoneDatabase.locations.values) {
        if (tz.TZDateTime.now(loc).timeZoneOffset == offset) {
          tz.setLocalLocation(loc);
          break;
        }
      }
    } catch (_) {
      // Fall back to UTC-based tz.local; reminders still fire, possibly
      // offset — better than crashing on exotic devices.
    }
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _plugin.initialize(settings);

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
  }

  static Future<(int, int)> morningTime() => _time(_morningKey, 7, 30);
  static Future<(int, int)> eveningTime() => _time(_eveningKey, 20, 0);

  static Future<(int, int)> _time(String key, int defH, int defM) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return (defH, defM);
    final parts = raw.split(':');
    return (int.parse(parts[0]), int.parse(parts[1]));
  }

  static Future<void> setMorningTime(int h, int m) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_morningKey, '$h:$m');
    await scheduleAll();
  }

  static Future<void> setEveningTime(int h, int m) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_eveningKey, '$h:$m');
    await scheduleAll();
  }

  /// (Re)schedule both daily reminders.
  static Future<void> scheduleAll() async {
    final (mh, mm) = await morningTime();
    final (eh, em) = await eveningTime();
    await _scheduleDaily(morningId, mh, mm, 'Good morning! ☀️',
        'Check today\'s weather and swipe through your outfit picks.');
    await _scheduleDaily(eveningId, eh, em, 'How did today go? 🌙',
        'Log what you wore and how comfortable it felt — it makes tomorrow\'s picks smarter.');
  }

  static Future<void> _scheduleDaily(
      int id, int hour, int minute, String title, String body) async {
    var when = tz.TZDateTime(
        tz.local,
        tz.TZDateTime.now(tz.local).year,
        tz.TZDateTime.now(tz.local).month,
        tz.TZDateTime.now(tz.local).day,
        hour,
        minute);
    if (when.isBefore(tz.TZDateTime.now(tz.local))) {
      when = when.add(const Duration(days: 1));
    }
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'closetcast_daily',
        'Daily reminders',
        channelDescription: 'Morning outfit picks and evening check-in',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    try {
      await _plugin.zonedSchedule(
        id, title, body, when, details,
        // Inexact is fine for a wardrobe reminder and avoids the
        // SCHEDULE_EXACT_ALARM permission dance on Android 12+.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time, // repeat daily
        // iOS-only semantics, but required by the v18 API surface.
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {
      // Never let notification scheduling break app startup.
    }
  }
}
