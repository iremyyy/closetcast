import 'package:flutter/material.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../ml/engine.dart';
import '../ml/outfit_builder.dart';
import '../services/weather.dart';
import 'widgets.dart';

/// Trip/packing mode: destination + dates -> forecast -> packing list.
class TripScreen extends StatefulWidget {
  const TripScreen({super.key});

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  final _cityCtrl = TextEditingController();
  List<Place> _places = [];
  Place? _place;
  DateTimeRange? _range;
  bool _loading = false;
  String? _error;
  List<WeatherSnapshot> _days = [];
  List<ClothingItem> _packList = [];

  Future<void> _search() async {
    if (_cityCtrl.text.trim().isEmpty) return;
    setState(() => _loading = true);
    try {
      final results = await WeatherService.searchCity(_cityCtrl.text.trim());
      setState(() {
        _places = results;
        _loading = false;
        _error = results.isEmpty ? 'No city found for that name.' : null;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Search failed — are you online?';
      });
    }
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 15)), // Open-Meteo forecast limit
    );
    if (range != null) setState(() => _range = range);
  }

  Future<void> _plan() async {
    final place = _place;
    final range = _range;
    if (place == null || range == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final days =
          await WeatherService.fetchRange(place, range.start, range.end);
      final db = AppDb.instance;
      final closet = await db.allItems();
      final model = ComfortModel(
          wearLogs: await db.allWearLogs(), swipeLogs: await db.allSwipeLogs());

      // Build one outfit per day, union the items = packing list.
      final packIds = <String>{};
      final pack = <ClothingItem>[];
      for (final day in days) {
        final builder = OutfitBuilder(
            model: model, closet: closet, seed: day.date.millisecondsSinceEpoch);
        final deck = builder.buildDeck(day, count: 1);
        final verdict = builder.jacketVerdict(day);
        for (final item in [
          ...deck.expand((o) => o.items),
          if (verdict.jacket != null) verdict.jacket!,
        ]) {
          if (packIds.add(item.id)) pack.add(item);
        }
      }
      setState(() {
        _days = days;
        _packList = pack;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Could not fetch that forecast: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Trip packing')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _cityCtrl,
            decoration: InputDecoration(
              labelText: 'Destination city',
              border: const OutlineInputBorder(),
              suffixIcon:
                  IconButton(onPressed: _search, icon: const Icon(Icons.search)),
            ),
            onSubmitted: (_) => _search(),
          ),
          if (_places.isNotEmpty)
            ..._places.map((p) => RadioListTile<Place>(
                  title: Text(p.name),
                  value: p,
                  groupValue: _place,
                  onChanged: (v) => setState(() => _place = v),
                )),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _pickDates,
            icon: const Icon(Icons.date_range),
            label: Text(_range == null
                ? 'Pick travel dates'
                : '${_range!.start.toString().split(' ').first} → ${_range!.end.toString().split(' ').first}'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _place != null && _range != null && !_loading
                ? _plan
                : null,
            icon: const Icon(Icons.luggage),
            label: const Text('Build packing list'),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_error!,
                  style: TextStyle(color: theme.colorScheme.error)),
            ),
          if (_days.isNotEmpty) ...[
            const Divider(height: 32),
            Text('Forecast', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            ..._days.map((d) => ListTile(
                  dense: true,
                  leading: Text(WeatherService.iconForCode(d.weatherCode),
                      style: const TextStyle(fontSize: 22)),
                  title: Text(d.date.toString().split(' ').first),
                  subtitle: Text(
                      '${d.tempMinC.round()}–${d.tempMaxC.round()}°C · ${d.rainProb.round()}% rain · ${d.windKmh.round()} km/h'),
                )),
            const SizedBox(height: 8),
            Text('Pack these (${_packList.length})',
                style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _packList.map((i) => ItemChip(i)).toList(),
            ),
            const SizedBox(height: 24),
          ],
        ],
      ),
    );
  }
}
