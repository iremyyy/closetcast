import 'package:flutter/material.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../services/weather.dart';
import 'widgets.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<WearLog> _logs = [];
  Map<String, ClothingItem> _items = {};
  Map<String, List<SwipeLog>> _swipesByDay = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = AppDb.instance;
    final logs = await db.allWearLogs();
    final items = await db.allItems();
    final swipes = await db.allSwipeLogs();
    final byDay = <String, List<SwipeLog>>{};
    for (final s in swipes) {
      byDay.putIfAbsent(s.dateKey, () => []).add(s);
    }
    if (!mounted) return;
    setState(() {
      _logs = logs;
      _items = {for (final i in items) i.id: i};
      _swipesByDay = byDay;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_logs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No days logged yet.\nDo your first evening check-in tonight!',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
        ),
      );
    }

    const comfortEmoji = ['🥶', '🧊', '😌', '🌡️', '🥵'];

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _logs.length,
        itemBuilder: (context, i) {
          final log = _logs[i];
          final w = log.weather;
          final swipes = _swipesByDay[log.dateKey] ?? [];
          final likes = swipes.where((s) => s.liked).length;
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(WeatherService.iconForCode(w.weatherCode),
                          style: const TextStyle(fontSize: 24)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(log.dateKey,
                                style: theme.textTheme.titleMedium),
                            Text(
                              '${w.tempMinC.round()}–${w.tempMaxC.round()}°C · '
                              '${w.rainProb.round()}% rain · ${w.windKmh.round()} km/h wind',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      Text(comfortEmoji[log.comfort - 1],
                          style: const TextStyle(fontSize: 24)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: log.itemIds
                        .map((id) => _items[id])
                        .whereType<ClothingItem>()
                        .map((item) => ItemChip(item))
                        .toList(),
                  ),
                  if (log.gotRainedOn ||
                      log.windWasIssue ||
                      log.jacketUnnecessary ||
                      log.neededMoreLayers ||
                      swipes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        [
                          if (log.gotRainedOn) 'got rained on',
                          if (log.windWasIssue) 'windy',
                          if (log.jacketUnnecessary) 'jacket unnecessary',
                          if (log.neededMoreLayers) 'needed layers',
                          if (swipes.isNotEmpty)
                            '$likes/${swipes.length} picks liked',
                        ].join(' · '),
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
