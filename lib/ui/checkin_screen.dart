import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../data/db.dart';
import '../data/models.dart';
import 'widgets.dart';

/// End-of-day check-in: what did you actually wear, and how did it feel?
class CheckinScreen extends StatefulWidget {
  final WeatherSnapshot weather;
  final List<String> prefill;
  const CheckinScreen(
      {super.key, required this.weather, this.prefill = const []});

  @override
  State<CheckinScreen> createState() => _CheckinScreenState();
}

class _CheckinScreenState extends State<CheckinScreen> {
  List<ClothingItem> _closet = [];
  final Set<String> _selected = {};
  double _comfort = 3;
  bool _gotRainedOn = false;
  bool _windWasIssue = false;
  bool _jacketUnnecessary = false;
  bool _neededMoreLayers = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await AppDb.instance.allItems();
    final dateKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final existing = await AppDb.instance.wearLogForDate(dateKey);
    if (!mounted) return;
    setState(() {
      _closet = items;
      if (existing != null) {
        _selected.addAll(existing.itemIds);
        _comfort = existing.comfort.toDouble();
        _gotRainedOn = existing.gotRainedOn;
        _windWasIssue = existing.windWasIssue;
        _jacketUnnecessary = existing.jacketUnnecessary;
        _neededMoreLayers = existing.neededMoreLayers;
      } else {
        _selected.addAll(widget.prefill); // one tap if the rec was right
      }
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pick at least one item you wore')));
      return;
    }
    final dateKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final existing = await AppDb.instance.wearLogForDate(dateKey);
    await AppDb.instance.upsertWearLog(WearLog(
      id: const Uuid().v4(),
      dateKey: dateKey,
      weather: widget.weather,
      itemIds: _selected.toList(),
      comfort: _comfort.round(),
      gotRainedOn: _gotRainedOn,
      windWasIssue: _windWasIssue,
      jacketUnnecessary: _jacketUnnecessary,
      neededMoreLayers: _neededMoreLayers,
    ));
    // Only bump wear counters the first time a day is logged.
    if (existing == null) {
      await AppDb.instance.bumpWearCounts(_selected.toList());
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Logged! Tomorrow\'s picks just got smarter. ✨')));

    // Laundry nudge: anything worn 3+ times since its last wash?
    final fresh = await AppDb.instance.allItems();
    final tired = fresh
        .where((i) =>
            _selected.contains(i.id) && !i.inLaundry && i.wornSinceWash >= 3)
        .toList();
    if (tired.isNotEmpty && mounted) {
      final toWash = await showDialog<List<String>>(
        context: context,
        builder: (c) {
          final picked = {for (final i in tired) i.id: true};
          return StatefulBuilder(
            builder: (c, setD) => AlertDialog(
              title: const Text('Laundry time? 🧺'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('These have been worn 3+ times since their last wash:'),
                  ...tired.map((i) => CheckboxListTile(
                        dense: true,
                        title: Text('${i.name} (${i.wornSinceWash}× since wash)'),
                        value: picked[i.id],
                        onChanged: (v) => setD(() => picked[i.id] = v ?? false),
                      )),
                ],
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, <String>[]),
                    child: const Text('Not yet')),
                FilledButton(
                  onPressed: () => Navigator.pop(c,
                      picked.entries.where((e) => e.value).map((e) => e.key).toList()),
                  child: const Text('Mark as in laundry'),
                ),
              ],
            ),
          );
        },
      );
      if (toWash != null && toWash.isNotEmpty) {
        await AppDb.instance.sendToLaundry(toWash);
      }
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) {
      return Scaffold(
          appBar: AppBar(title: const Text('Evening check-in')),
          body: const Center(child: CircularProgressIndicator()));
    }

    final byCategory = <Category, List<ClothingItem>>{};
    for (final i in _closet) {
      byCategory.putIfAbsent(i.category, () => []).add(i);
    }

    const comfortLabels = [
      'Way too cold 🥶',
      'A bit cold',
      'Just right 😌',
      'A bit warm',
      'Way too warm 🥵',
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Evening check-in')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('What did you wear today?', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('Pre-filled with the outfit you liked — adjust if needed.',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          ...byCategory.entries.map((e) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child:
                        Text(e.key.label, style: theme.textTheme.titleSmall),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: e.value
                        .map((item) => FilterChip(
                              avatar: ItemThumb(item, size: 24),
                              label: Text(item.name),
                              selected: _selected.contains(item.id),
                              onSelected: (sel) => setState(() {
                                sel
                                    ? _selected.add(item.id)
                                    : _selected.remove(item.id);
                              }),
                            ))
                        .toList(),
                  ),
                ],
              )),
          const Divider(height: 32),
          Text('How did it feel?', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(comfortLabels[_comfort.round() - 1],
              style: theme.textTheme.titleMedium
                  ?.copyWith(color: theme.colorScheme.primary)),
          Slider(
            value: _comfort,
            min: 1,
            max: 5,
            divisions: 4,
            onChanged: (v) => setState(() => _comfort = v),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: const Text('Got rained on ☔'),
                selected: _gotRainedOn,
                onSelected: (v) => setState(() => _gotRainedOn = v),
              ),
              FilterChip(
                label: const Text('Wind was an issue 💨'),
                selected: _windWasIssue,
                onSelected: (v) => setState(() => _windWasIssue = v),
              ),
              FilterChip(
                label: const Text('Jacket unnecessary'),
                selected: _jacketUnnecessary,
                onSelected: (v) => setState(() => _jacketUnnecessary = v),
              ),
              FilterChip(
                label: const Text('Needed more layers'),
                selected: _neededMoreLayers,
                onSelected: (v) => setState(() => _neededMoreLayers = v),
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: const Text('Save today\'s log'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
