import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/db.dart';
import '../data/models.dart';

/// Full-closet JSON export/import so the wardrobe and learning history
/// survive reinstalls and phone changes. Photos are not embedded (paths only).
class ExportService {
  static Future<void> exportAll() async {
    final db = AppDb.instance;
    final data = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'items': (await db.allItems()).map((e) => e.toMap()).toList(),
      'wearLogs': (await db.allWearLogs()).map((e) => e.toMap()).toList(),
      'swipeLogs': (await db.allSwipeLogs()).map((e) => e.toMap()).toList(),
    };
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now().toIso8601String().split('T').first;
    final file = File('${dir.path}/closetcast-backup-$stamp.json');
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    await Share.shareXFiles([XFile(file.path)],
        subject: 'ClosetCast backup $stamp');
  }

  /// Returns a human-readable summary, or throws with a readable message.
  static Future<String> importFromPicker() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    final path = picked?.files.single.path;
    if (path == null) throw Exception('No file selected');
    final raw = await File(path).readAsString();
    final j = jsonDecode(raw) as Map<String, dynamic>;

    final db = AppDb.instance;
    var items = 0, wears = 0, swipes = 0;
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
    return 'Imported $items items, $wears wear logs, $swipes swipes';
  }
}
