import 'dart:io';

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
  List<SavedFit> _fits = [];
  Map<String, ClothingItem> _items = {};
  Map<String, List<SwipeLog>> _swipesByDay = {};
  bool _loading = true;
  int _view = 0; // 0 = days, 1 = fits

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
    final fits = await db.allFits();
    if (!mounted) return;
    setState(() {
      _logs = logs;
      _fits = fits;
      _items = {for (final i in items) i.id: i};
      _swipesByDay = byDay;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                  value: 0, label: Text('Days'), icon: Icon(Icons.event_note)),
              ButtonSegment(
                  value: 1,
                  label: Text('Fits'),
                  icon: Icon(Icons.photo_library_outlined)),
            ],
            selected: {_view},
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
        ),
        Expanded(child: _view == 0 ? _daysView(theme) : _fitsView(theme)),
      ],
    );
  }

  Widget _fitsView(ThemeData theme) {
    if (_fits.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No fits yet.\nSnap "Log today\'s fit" on the Today tab!',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.72,
      ),
      itemCount: _fits.length,
      itemBuilder: (context, i) {
        final fit = _fits[i];
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _showFit(fit),
            onLongPress: () => _deleteFit(fit),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: File(fit.photoPath).existsSync()
                      ? Image.file(File(fit.photoPath),
                          width: double.infinity, fit: BoxFit.cover)
                      : const Center(child: Icon(Icons.image_not_supported)),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    '${fit.dateKey} · ${fit.weather.tempC.round()}°C · ${fit.itemIds.length} items',
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showFit(SavedFit fit) {
    showModalBottomSheet(
      context: context,
      builder: (c) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fit from ${fit.dateKey}',
                style: Theme.of(c).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
                '${fit.weather.tempC.round()}°C · ${fit.weather.rainProb.round()}% rain · ${fit.weather.windKmh.round()} km/h wind',
                style: Theme.of(c).textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: fit.itemIds
                  .map((id) => _items[id])
                  .whereType<ClothingItem>()
                  .map((i) => ItemChip(i))
                  .toList(),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteFit(SavedFit fit) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this fit?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await AppDb.instance.deleteFit(fit.id);
      _load();
    }
  }

  Widget _daysView(ThemeData theme) {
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
