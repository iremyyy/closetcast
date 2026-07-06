import 'package:flutter/material.dart';

import '../data/db.dart';
import '../data/models.dart';
import 'widgets.dart';

/// Wear-frequency stats: what earns its place, what's dead weight.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  List<ClothingItem> _items = [];
  int _loggedDays = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await AppDb.instance.allItems();
    final logs = await AppDb.instance.allWearLogs();
    items.sort((a, b) => b.timesWorn.compareTo(a.timesWorn));
    if (!mounted) return;
    setState(() {
      _items = items;
      _loggedDays = logs.length;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());

    final worn = _items.where((i) => i.timesWorn > 0).toList();
    final never = _items.where((i) => i.timesWorn == 0).toList();
    final maxWorn = worn.isEmpty ? 1 : worn.first.timesWorn;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _bigStat(theme, '$_loggedDays', 'days logged'),
                  _bigStat(theme, '${_items.length}', 'items'),
                  _bigStat(theme, '${never.length}', 'never worn'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (worn.isNotEmpty) ...[
            Text('Most worn', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            ...worn.take(15).map((i) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ItemThumb(i, size: 44),
                  title: Text(i.name),
                  subtitle: LinearProgressIndicator(
                    value: i.timesWorn / maxWorn,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  trailing: Text('${i.timesWorn}×',
                      style: theme.textTheme.titleMedium),
                )),
          ],
          if (never.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Closet dead weight 🪦', style: theme.textTheme.titleLarge),
            Text('Worn 0 times since you started logging.',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: never.map((i) => ItemChip(i)).toList(),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _bigStat(ThemeData theme, String value, String label) => Column(
        children: [
          Text(value,
              style: theme.textTheme.headlineMedium
                  ?.copyWith(color: theme.colorScheme.primary)),
          Text(label, style: theme.textTheme.labelMedium),
        ],
      );
}
