import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db.dart';
import '../data/models.dart';

/// Full-closet JSON export/import so the wardrobe and learning history
/// survive reinstalls and phone changes. Photos are not embedded (paths only).
class ExportService {
  static Future<String> _buildJson() async {
    final db = AppDb.instance;
    final data = {
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'items': (await db.allItems()).map((e) => e.toMap()).toList(),
      'wearLogs': (await db.allWearLogs()).map((e) => e.toMap()).toList(),
      'swipeLogs': (await db.allSwipeLogs()).map((e) => e.toMap()).toList(),
      'fits': (await db.allFits()).map((e) => e.toMap()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  static Future<String> importJson(String raw) async {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final db = AppDb.instance;
    var items = 0, wears = 0, swipes = 0, fits = 0;
    for (final m in (j['items'] as List? ?? [])) {
      await db.upsertItem(ClothingItem.fromMap((m as Map).cast()));
      items++;
    }
    for (final m in (j['wearLogs'] as List? ?? [])) {
      await db.upsertWearLog(WearLog.fromMap((m as Map).cast()));
      wears++;
    }
    for (final m in (j['swipeLogs'] as List? ?? [])) {
      await db.insertSwipe(SwipeLog.fromMap((m as Map).cast()));
      swipes++;
    }
    for (final m in (j['fits'] as List? ?? [])) {
      await db.insertFit(SavedFit.fromMap((m as Map).cast()));
      fits++;
    }
    return 'Imported $items items, $wears wear logs, $swipes swipes, $fits fits';
  }

  static Future<void> exportAll() async {
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().toIso8601String().split('T').first;
    final file = File('${dir.path}/closetcast-backup-$stamp.json');
    await file.writeAsString(await _buildJson());
    await Share.shareXFiles([XFile(file.path)],
        subject: 'ClosetCast backup $stamp');
  }

  /// Returns a human-readable summary, or throws with a readable message.
  static Future<String> importFromPicker() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = picked?.files.single.path;
    if (path == null) throw Exception('No file selected');
    return importJson(await File(path).readAsString());
  }
}

/// Silent weekly backups into app storage — insurance against data mishaps
/// without the user thinking about it. Keeps the 4 most recent.
class AutoBackup {
  static const _lastKey = 'last_auto_backup';

  static Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory(p.join(docs.path, 'backups'));
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  /// Call on app launch; runs at most once per 7 days.
  static Future<void> maybeRun() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(_lastKey) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - last < 7 * 24 * 3600 * 1000) return;

      final dir = await _dir();
      final stamp = DateTime.now().toIso8601String().split('T').first;
      final file = File(p.join(dir.path, 'auto-$stamp.json'));
      await file.writeAsString(await ExportService._buildJson());
      await prefs.setInt(_lastKey, now);

      // Prune to the 4 newest.
      final files = await list();
      for (final f in files.skip(4)) {
        try {
          await f.delete();
        } catch (_) {}
      }
    } catch (_) {
      // Backups must never break app startup.
    }
  }

  /// Newest first.
  static Future<List<File>> list() async {
    final dir = await _dir();
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static Future<String> restore(File f) async =>
      ExportService.importJson(await f.readAsString());
}
