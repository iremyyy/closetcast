import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../services/autotag.dart';
import 'widgets.dart';

class ItemEditScreen extends StatefulWidget {
  final ClothingItem? item;
  const ItemEditScreen({super.key, this.item});

  @override
  State<ItemEditScreen> createState() => _ItemEditScreenState();
}

class _ItemEditScreenState extends State<ItemEditScreen> {
  late final TextEditingController _name;
  late Category _category;
  late int _warmth;
  late bool _waterproof;
  late bool _inLaundry;
  late Set<String> _occasions;
  int? _colorValue;
  String? _photoPath;
  bool _analyzing = false;
  List<String> _detectedLabels = [];

  bool get isNew => widget.item == null;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _name = TextEditingController(text: it?.name ?? '');
    _category = it?.category ?? Category.top;
    _warmth = it?.warmth ?? 2;
    _waterproof = it?.waterproof ?? false;
    _inLaundry = it?.inLaundry ?? false;
    _occasions = {...(it?.occasions ?? ['casual'])};
    _colorValue = it?.colorValue;
    _photoPath = it?.photoPath;
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picked = await ImagePicker()
          .pickImage(source: source, maxWidth: 1200, imageQuality: 85);
      if (picked == null) return;
      // Copy into app storage so the photo survives gallery cleanups.
      final dir = await getApplicationDocumentsDirectory();
      final photosDir = Directory(p.join(dir.path, 'photos'));
      if (!photosDir.existsSync()) photosDir.createSync(recursive: true);
      final dest =
          p.join(photosDir.path, '${const Uuid().v4()}${p.extension(picked.path)}');
      await File(picked.path).copy(dest);
      setState(() {
        _photoPath = dest;
        _analyzing = true;
      });

      // On-device auto-tagging: pre-fill fields, always editable.
      final tags = await AutoTagService.analyze(dest);
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _detectedLabels = tags.rawLabels;
        if (tags.category != null && isNew) _category = tags.category!;
        if (tags.warmth != null && isNew) _warmth = tags.warmth!;
        if (tags.waterproof && isNew) _waterproof = true;
        if (tags.dominantColor != null) _colorValue = tags.dominantColor;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _analyzing = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Photo failed: $e — you can still save manually.')));
    }
  }

  /// RGB distance for the duplicate guard.
  double _colorDist(int a, int b) {
    final dr = ((a >> 16) & 0xFF) - ((b >> 16) & 0xFF);
    final dg = ((a >> 8) & 0xFF) - ((b >> 8) & 0xFF);
    final db = (a & 0xFF) - (b & 0xFF);
    return (dr * dr + dg * dg + db * db).toDouble();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Give it a name first')));
      return;
    }

    // Duplicate guard: warn when a NEW item looks like an existing one
    // (same category, very close color).
    if (isNew && _colorValue != null) {
      final existing = await AppDb.instance.allItems();
      ClothingItem? similar;
      for (final i in existing) {
        if (i.category != _category || i.colorValue == null) continue;
        if (_colorDist(i.colorValue!, _colorValue!) <= 60 * 60) {
          similar = i;
          break;
        }
      }
      if (similar != null && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Possible duplicate'),
            content: Text(
                'This looks a lot like "${similar!.name}" already in your '
                'closet (same category, similar color). Add anyway?'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Add anyway')),
            ],
          ),
        );
        if (proceed != true) return;
      }
    }

    final item = ClothingItem(
      id: widget.item?.id ?? const Uuid().v4(),
      name: _name.text.trim(),
      category: _category,
      warmth: _warmth,
      waterproof: _waterproof,
      colorValue: _colorValue,
      occasions: _occasions.toList(),
      photoPath: _photoPath,
      inLaundry: _inLaundry,
      timesWorn: widget.item?.timesWorn ?? 0,
      // Tossing it in the laundry resets the wear-since-wash counter.
      wornSinceWash: (_inLaundry && !(widget.item?.inLaundry ?? false))
          ? 0
          : (widget.item?.wornSinceWash ?? 0),
      isSample: false, // editing a sample makes it "yours"
    );
    await AppDb.instance.upsertItem(item);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete item?'),
        content: Text('Remove "${widget.item!.name}" from your closet?'),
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
      await AppDb.instance.deleteItem(widget.item!.id);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(isNew ? 'Add clothing' : 'Edit clothing'),
        actions: [
          if (!isNew)
            IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Photo + auto-tag
          Center(
            child: Column(
              children: [
                if (_photoPath != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.file(File(_photoPath!),
                        width: 180, height: 180, fit: BoxFit.cover),
                  )
                else
                  Container(
                    width: 180,
                    height: 180,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.checkroom, size: 64),
                  ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _pickPhoto(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Camera'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _pickPhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Gallery'),
                    ),
                  ],
                ),
                if (_analyzing)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 8),
                        Text('Auto-detecting garment…'),
                      ],
                    ),
                  ),
                if (_detectedLabels.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Detected: ${_detectedLabels.join(', ')}',
                        style: theme.textTheme.labelSmall),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
                labelText: 'Name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<Category>(
            value: _category,
            decoration: const InputDecoration(
                labelText: 'Category', border: OutlineInputBorder()),
            items: Category.values
                .map((c) => DropdownMenuItem(value: c, child: Text(c.label)))
                .toList(),
            onChanged: (c) => setState(() => _category = c!),
          ),
          const SizedBox(height: 16),
          Text('Warmth', style: theme.textTheme.titleSmall),
          Row(
            children: [
              Expanded(
                child: Slider(
                  value: _warmth.toDouble(),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  label: '$_warmth',
                  onChanged: (v) => setState(() => _warmth = v.round()),
                ),
              ),
              WarmthDots(_warmth),
            ],
          ),
          SwitchListTile(
            title: const Text('Waterproof'),
            subtitle: const Text('Keeps rain out (shell, boots, umbrella…)'),
            value: _waterproof,
            onChanged: (v) => setState(() => _waterproof = v),
          ),
          SwitchListTile(
            title: const Text('In laundry'),
            subtitle: const Text('Won\'t be recommended until turned off'),
            value: _inLaundry,
            onChanged: (v) => setState(() => _inLaundry = v),
          ),
          const SizedBox(height: 8),
          Text('Occasions', style: theme.textTheme.titleSmall),
          Wrap(
            spacing: 8,
            children: occasionTags
                .map((o) => FilterChip(
                      label: Text(o),
                      selected: _occasions.contains(o),
                      onSelected: (sel) => setState(() {
                        sel ? _occasions.add(o) : _occasions.remove(o);
                      }),
                    ))
                .toList(),
          ),
          if (_colorValue != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Text('Color: ', style: theme.textTheme.titleSmall),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Color(_colorValue!),
                    shape: BoxShape.circle,
                    border: Border.all(color: theme.colorScheme.outline),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check),
            label: Text(isNew ? 'Add to closet' : 'Save changes'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
