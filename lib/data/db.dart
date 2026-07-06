import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';
import 'seed.dart';

/// Single sqflite database for the whole app.
class AppDb {
  AppDb._();
  static final AppDb instance = AppDb._();

  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'closetcast.db'),
      version: 1,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE items (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            category TEXT NOT NULL,
            warmth INTEGER NOT NULL,
            waterproof INTEGER NOT NULL,
            colorValue INTEGER,
            tags TEXT NOT NULL,
            occasions TEXT NOT NULL,
            photoPath TEXT,
            inLaundry INTEGER NOT NULL,
            timesWorn INTEGER NOT NULL,
            notes TEXT,
            isSample INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE wear_logs (
            id TEXT PRIMARY KEY,
            dateKey TEXT NOT NULL,
            weather TEXT NOT NULL,
            itemIds TEXT NOT NULL,
            comfort INTEGER NOT NULL,
            gotRainedOn INTEGER NOT NULL,
            windWasIssue INTEGER NOT NULL,
            jacketUnnecessary INTEGER NOT NULL,
            neededMoreLayers INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE swipe_logs (
            id TEXT PRIMARY KEY,
            dateKey TEXT NOT NULL,
            weather TEXT NOT NULL,
            itemIds TEXT NOT NULL,
            outfitWarmth REAL NOT NULL,
            liked INTEGER NOT NULL
          )
        ''');
        // Starter wardrobe so the app is never empty on first launch.
        for (final item in buildStarterWardrobe()) {
          await db.insert('items', item.toMap());
        }
      },
    );
    return _db!;
  }

  // ---------- items ----------

  Future<List<ClothingItem>> allItems() async {
    final rows = await (await db).query('items', orderBy: 'category, name');
    return rows.map(ClothingItem.fromMap).toList();
  }

  Future<void> upsertItem(ClothingItem item) async {
    await (await db).insert('items', item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteItem(String id) async {
    await (await db).delete('items', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> bumpWearCounts(List<String> ids) async {
    final d = await db;
    final batch = d.batch();
    for (final id in ids) {
      batch.rawUpdate(
          'UPDATE items SET timesWorn = timesWorn + 1 WHERE id = ?', [id]);
    }
    await batch.commit(noResult: true);
  }

  // ---------- wear logs ----------

  Future<List<WearLog>> allWearLogs() async {
    final rows = await (await db).query('wear_logs', orderBy: 'dateKey DESC');
    return rows.map(WearLog.fromMap).toList();
  }

  Future<WearLog?> wearLogForDate(String dateKey) async {
    final rows = await (await db)
        .query('wear_logs', where: 'dateKey = ?', whereArgs: [dateKey]);
    return rows.isEmpty ? null : WearLog.fromMap(rows.first);
  }

  Future<void> upsertWearLog(WearLog log) async {
    final d = await db;
    // One log per day: replace any existing entry for the same date.
    await d.delete('wear_logs', where: 'dateKey = ?', whereArgs: [log.dateKey]);
    await d.insert('wear_logs', log.toMap());
  }

  // ---------- swipe logs ----------

  Future<List<SwipeLog>> allSwipeLogs() async {
    final rows = await (await db).query('swipe_logs', orderBy: 'dateKey DESC');
    return rows.map(SwipeLog.fromMap).toList();
  }

  Future<void> insertSwipe(SwipeLog log) async {
    await (await db).insert('swipe_logs', log.toMap());
  }

  Future<List<SwipeLog>> swipesForDate(String dateKey) async {
    final rows = await (await db)
        .query('swipe_logs', where: 'dateKey = ?', whereArgs: [dateKey]);
    return rows.map(SwipeLog.fromMap).toList();
  }
}
