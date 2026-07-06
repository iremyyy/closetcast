import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../services/fit_detect.dart';
import 'checkin_screen.dart';
import 'widgets.dart';

enum _Action { matched, addNew, skip }

class _Row {
  final DetectedGarment garment;
  _Action action;
  ClothingItem? chosenMatch;
  final TextEditingController nameCtrl;
  _Row(this.garment)
      : action = garment.match != null ? _Action.matched : _Action.addNew,
        chosenMatch = garment.match,
        nameCtrl = TextEditingController(text: garment.suggestedName);
}

/// Review screen after snapping an outfit photo: confirm matches, edit and
/// approve new items, then save the fit + jump into the evening check-in.
class FitLogScreen extends StatefulWidget {
  final String photoPath;
  final WeatherSnapshot weather;
  const FitLogScreen(
      {super.key, required this.photoPath, required this.weather});

  @override
  State<FitLogScreen> createState() => _FitLogScreenState();
}

class _FitLogScreenState extends State<FitLogScreen> {
  List<ClothingItem> _closet = [];
  List<_Row> _rows = [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _analyze();
  }

  Future<void> _analyze() async {
    final closet = await AppDb.instance.allItems();
    final garments =
        await FitDetectService.analyzeOutfitPhoto(widget.photoPath, closet);
    if (!mounted) return;
    setState(() {
      _closet = closet;
      _rows = garments.map(_Row.new).toList();
      _loading = false;
    });
  }

  Future<void> _pickMatch(_Row row) async {
    final candidates =
        _closet.where((i) => i.category == row.garment.category).toList();
    final chosen = await showModalBottomSheet<ClothingItem>(
      context: context,
      builder: (c) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Which item is this?',
              style: Theme.of(c).textTheme.titleMedium),
          const SizedBox(height: 8),
          ...candidates.map((i) => ListTile(
                leading: ItemThumb(i, size: 44),
                title: Text(i.name),
                onTap: () => Navigator.pop(c, i),
              )),
        ],
      ),
    );
    if (chosen != null) {
      setState(() {
        row.action = _Action.matched;
        row.chosenMatch = chosen;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final db = AppDb.instance;
      final docs = await getApplicationDocumentsDirectory();
      final photosDir = Directory(p.join(docs.path, 'photos'));
      if (!photosDir.existsSync()) photosDir.createSync(recursive: true);

      final wornIds = <String>[];
      for (final row in _rows) {
        switch (row.action) {
          case _Action.skip:
            break;
          case _Action.matched:
            if (row.chosenMatch != null) wornIds.add(row.chosenMatch!.id);
          case _Action.addNew:
            // Persist the crop as the new item's photo.
            final dest = p.join(photosDir.path,
                '${const Uuid().v4()}${p.extension(row.garment.cropPath)}');
            String? photo;
            try {
              await File(row.garment.cropPath).copy(dest);
              photo = dest;
            } catch (_) {}
            final item = ClothingItem(
              id: const Uuid().v4(),
              name: row.nameCtrl.text.trim().isEmpty
                  ? row.garment.suggestedName
                  : row.nameCtrl.text.trim(),
              category: row.garment.category,
              warmth: row.garment.warmth,
              waterproof: row.garment.waterproof,
              colorValue: row.garment.colorValue,
              photoPath: photo,
            );
            await db.upsertItem(item);
            wornIds.add(item.id);
        }
      }

      if (wornIds.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Nothing selected — match, add, or retake.')));
          setState(() => _saving = false);
        }
        return;
      }

      // Keep the full outfit photo and save the fit.
      final fitPhoto = p.join(
          photosDir.path, 'fit-${const Uuid().v4()}${p.extension(widget.photoPath)}');
      await File(widget.photoPath).copy(fitPhoto);
      await db.insertFit(SavedFit(
        id: const Uuid().v4(),
        dateKey: DateFormat('yyyy-MM-dd').format(DateTime.now()),
        photoPath: fitPhoto,
        itemIds: wornIds,
        weather: widget.weather,
      ));

      if (!mounted) return;
      // Straight into the check-in, pre-filled with what was detected.
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) =>
              CheckinScreen(weather: widget.weather, prefill: wornIds),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save fit: $e')));
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Today\'s fit')),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Detecting your clothes…'),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.file(File(widget.photoPath),
                      height: 220, fit: BoxFit.cover),
                ),
                const SizedBox(height: 12),
                if (_rows.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Couldn\'t recognize garments in this photo. Try a '
                        'clearer, well-lit shot — or add items manually from '
                        'the Closet tab.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  )
                else ...[
                  Text('Found ${_rows.length} garment${_rows.length == 1 ? '' : 's'} '
                      '— confirm before anything is saved:',
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  ..._rows.map(_rowCard),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check),
                    label: const Text('Save fit & continue to check-in'),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  Widget _rowCard(_Row row) {
    final theme = Theme.of(context);
    final g = row.garment;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.file(File(g.cropPath),
                      width: 56, height: 56, fit: BoxFit.cover),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(g.category.label, style: theme.textTheme.titleSmall),
                      if (g.labels.isNotEmpty)
                        Text(g.labels.take(3).join(', '),
                            style: theme.textTheme.labelSmall),
                    ],
                  ),
                ),
                if (g.colorValue != null)
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                        color: Color(g.colorValue!), shape: BoxShape.circle),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedButton<_Action>(
              segments: [
                if (row.chosenMatch != null || g.match != null)
                  const ButtonSegment(
                      value: _Action.matched,
                      label: Text('Match'),
                      icon: Icon(Icons.link)),
                const ButtonSegment(
                    value: _Action.addNew,
                    label: Text('New item'),
                    icon: Icon(Icons.add)),
                const ButtonSegment(
                    value: _Action.skip,
                    label: Text('Skip'),
                    icon: Icon(Icons.close)),
              ],
              selected: {row.action},
              onSelectionChanged: (s) => setState(() => row.action = s.first),
            ),
            const SizedBox(height: 8),
            if (row.action == _Action.matched)
              Row(
                children: [
                  if (row.chosenMatch != null) ...[
                    ItemThumb(row.chosenMatch!, size: 32),
                    const SizedBox(width: 8),
                    Expanded(child: Text(row.chosenMatch!.name)),
                  ] else
                    const Expanded(child: Text('No match chosen')),
                  TextButton(
                      onPressed: () => _pickMatch(row),
                      child: const Text('Change')),
                ],
              ),
            if (row.action == _Action.addNew)
              TextField(
                controller: row.nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Name for the new item',
                  border: OutlineInputBorder(),
                  isDense: true,
                  helperText:
                      'Warmth & details are guessed — fine-tune later in Closet',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
