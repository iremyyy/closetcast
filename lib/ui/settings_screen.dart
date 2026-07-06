import 'package:flutter/material.dart';

import '../services/export.dart';
import '../services/notifications.dart';
import '../services/weather.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  TimeOfDay _morning = const TimeOfDay(hour: 7, minute: 30);
  TimeOfDay _evening = const TimeOfDay(hour: 20, minute: 0);
  Place? _manualPlace;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (mh, mm) = await NotificationService.morningTime();
    final (eh, em) = await NotificationService.eveningTime();
    final place = await WeatherService.manualPlace();
    if (!mounted) return;
    setState(() {
      _morning = TimeOfDay(hour: mh, minute: mm);
      _evening = TimeOfDay(hour: eh, minute: em);
      _manualPlace = place;
    });
  }

  Future<void> _pickTime(bool morning) async {
    final t = await showTimePicker(
        context: context, initialTime: morning ? _morning : _evening);
    if (t == null) return;
    if (morning) {
      await NotificationService.setMorningTime(t.hour, t.minute);
      setState(() => _morning = t);
    } else {
      await NotificationService.setEveningTime(t.hour, t.minute);
      setState(() => _evening = t);
    }
  }

  Future<void> _pickCity() async {
    final ctrl = TextEditingController();
    List<Place> results = [];
    await showDialog(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Text('Set city manually'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(hintText: 'City name'),
                onSubmitted: (v) async {
                  final r = await WeatherService.searchCity(v);
                  setD(() => results = r);
                },
              ),
              ...results.take(4).map((p) => ListTile(
                    dense: true,
                    title: Text(p.name),
                    onTap: () async {
                      await WeatherService.saveManualPlace(p);
                      if (c.mounted) Navigator.pop(c);
                      _load();
                    },
                  )),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await WeatherService.saveManualPlace(null);
                if (c.mounted) Navigator.pop(c);
                _load();
              },
              child: const Text('Use device location'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const _SectionHeader('Location'),
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: const Text('Weather location'),
            subtitle: Text(_manualPlace?.name ?? 'Device location (automatic)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickCity,
          ),
          const _SectionHeader('Daily reminders'),
          ListTile(
            leading: const Icon(Icons.wb_sunny_outlined),
            title: const Text('Morning outfit reminder'),
            subtitle: Text(_morning.format(context)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickTime(true),
          ),
          ListTile(
            leading: const Icon(Icons.nightlight_outlined),
            title: const Text('Evening check-in reminder'),
            subtitle: Text(_evening.format(context)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _pickTime(false),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Card(
              color: theme.colorScheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '📱 Xiaomi tip: for reliable reminders, open Android '
                  'Settings → Apps → ClosetCast and enable "Autostart", then '
                  'set Battery saver to "No restrictions". MIUI/HyperOS '
                  'otherwise kills scheduled notifications.',
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onTertiaryContainer),
                ),
              ),
            ),
          ),
          const _SectionHeader('Backup'),
          ListTile(
            leading: const Icon(Icons.upload_outlined),
            title: const Text('Export everything as JSON'),
            subtitle: const Text('Closet, wear logs and swipe history'),
            onTap: () async {
              try {
                await ExportService.exportAll();
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Export failed: $e')));
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.history_outlined),
            title: const Text('Automatic weekly backups'),
            subtitle: const Text(
                'Saved silently inside the app every 7 days (kept: last 4)'),
            onTap: () async {
              final files = await AutoBackup.list();
              if (!context.mounted) return;
              showModalBottomSheet(
                context: context,
                builder: (c) => ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text('Auto-backups', style: theme.textTheme.titleMedium),
                    if (files.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                            'None yet — the first one is created a week after install.'),
                      ),
                    ...files.map((f) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.insert_drive_file_outlined),
                          title: Text(f.path.split('/').last),
                          trailing: TextButton(
                            child: const Text('Restore'),
                            onPressed: () async {
                              try {
                                final msg = await AutoBackup.restore(f);
                                if (c.mounted) {
                                  Navigator.pop(c);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(msg)));
                                }
                              } catch (e) {
                                if (c.mounted) {
                                  ScaffoldMessenger.of(c).showSnackBar(SnackBar(
                                      content: Text('Restore failed: $e')));
                                }
                              }
                            },
                          ),
                        )),
                  ],
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Import from JSON backup'),
            onTap: () async {
              try {
                final msg = await ExportService.importFromPicker();
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(msg)));
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Import failed: $e')));
                }
              }
            },
          ),
          const _SectionHeader('About'),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Private by design'),
            subtitle: Text(
                'All data stays on this phone. The only network call is the '
                'free Open-Meteo weather API. Units: °C.'),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}
