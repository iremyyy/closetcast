import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../ml/engine.dart';
import '../ml/outfit_builder.dart';
import '../services/weather.dart';
import 'checkin_screen.dart';
import 'fit_log_screen.dart';
import 'widgets.dart';

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => TodayScreenState();
}

class TodayScreenState extends State<TodayScreen> {
  WeatherResult? _weather;
  bool _loading = true;
  String? _error;

  List<ClothingItem> _closet = [];
  ComfortModel? _model;
  JacketVerdict? _jacket;
  List<OutfitRec> _deck = [];
  int _deckIndex = 0;
  OutfitRec? _topLiked;
  String _occasion = 'casual';
  final _swipedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final weather = await WeatherService.fetchToday();
      final db = AppDb.instance;
      final closet = await db.allItems();
      final model = ComfortModel(
        wearLogs: await db.allWearLogs(),
        swipeLogs: await db.allSwipeLogs(),
        fits: await db.allFits(),
      );
      if (weather == null) {
        setState(() {
          _loading = false;
          _error =
              'No weather available. Check your connection, or set a city manually in Settings.';
        });
        return;
      }
      final builder =
          OutfitBuilder(model: model, closet: closet, occasion: _occasion);
      setState(() {
        _weather = weather;
        _closet = closet;
        _model = model;
        _jacket = builder.jacketVerdict(weather.today);
        _deck = builder.buildDeck(weather.today);
        _deckIndex = 0;
        _topLiked = null;
        _swipedIds.clear();
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Something went wrong: $e';
      });
    }
  }

  void _reshuffle() {
    if (_weather == null || _model == null) return;
    final builder = OutfitBuilder(
        model: _model!,
        closet: _closet,
        occasion: _occasion,
        seed: DateTime.now().microsecondsSinceEpoch);
    setState(() {
      _deck = builder.buildDeck(_weather!.today);
      _deckIndex = 0;
    });
  }

  Future<void> _onSwipe(OutfitRec rec, bool liked) async {
    final w = _weather!.today;
    final dateKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
    await AppDb.instance.insertSwipe(SwipeLog(
      id: const Uuid().v4(),
      dateKey: dateKey,
      weather: w,
      itemIds: rec.itemIds,
      outfitWarmth: rec.totalWarmth,
      liked: liked,
    ));
    setState(() {
      if (liked && _topLiked == null) _topLiked = rec;
      _deckIndex++;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final w = _weather!.today;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _weatherCard(w),
          const SizedBox(height: 12),
          _jacketCard(),
          const SizedBox(height: 12),
          _occasionRow(),
          const SizedBox(height: 12),
          _deckSection(),
          const SizedBox(height: 12),
          _fitPhotoButton(),
          const SizedBox(height: 8),
          _checkinButton(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _weatherCard(WeatherSnapshot w) {
    final theme = Theme.of(context);
    Widget metric(IconData icon, String label, String value) => Column(
          children: [
            Icon(icon, size: 20),
            const SizedBox(height: 2),
            Text(value, style: theme.textTheme.labelLarge),
            Text(label, style: theme.textTheme.labelSmall),
          ],
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(WeatherService.iconForCode(w.weatherCode),
                    style: const TextStyle(fontSize: 40)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${w.tempC.round()}°C',
                          style: theme.textTheme.headlineMedium),
                      Text(
                          '${WeatherService.describeCode(w.weatherCode)} · feels like ${w.feelsLikeC.round()}°C',
                          style: theme.textTheme.bodyMedium),
                      Text(
                        '${_weather!.placeName}${_weather!.fromCache ? ' (cached)' : ''}',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                Text('${w.tempMinC.round()}° / ${w.tempMaxC.round()}°',
                    style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                metric(Icons.water_drop_outlined, 'Humidity',
                    '${w.humidity.round()}%'),
                metric(Icons.umbrella_outlined, 'Rain',
                    '${w.rainProb.round()}%'),
                metric(Icons.grain, 'Amount', '${w.rainMm.toStringAsFixed(1)}mm'),
                metric(Icons.air, 'Wind', '${w.windKmh.round()}km/h'),
                metric(Icons.wb_sunny_outlined, 'UV', w.uvIndex.round().toString()),
              ],
            ),
            if (_weather!.hourly.isNotEmpty) ...[
              const SizedBox(height: 14),
              SizedBox(
                height: 62,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: _weather!.hourly
                      .where((h) => h.time.hour % 3 == 0)
                      .map((h) => Padding(
                            padding: const EdgeInsets.only(right: 16),
                            child: Column(
                              children: [
                                Text('${h.time.hour}h',
                                    style: theme.textTheme.labelSmall),
                                Text('${h.tempC.round()}°',
                                    style: theme.textTheme.labelLarge),
                                Text('${h.rainProb.round()}%💧',
                                    style: theme.textTheme.labelSmall),
                              ],
                            ),
                          ))
                      .toList(),
                ),
              ),
              if ((w.tempMaxC - w.tempMinC) >= 8)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '↕ Big swing today (${w.tempMinC.round()}°→${w.tempMaxC.round()}°) — bring a layer you can take off.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.primary),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _jacketCard() {
    final j = _jacket;
    if (j == null) return const SizedBox.shrink();
    return Card(
      color: j.takeJacket
          ? Theme.of(context).colorScheme.primaryContainer
          : Theme.of(context).colorScheme.surfaceContainerHigh,
      child: ListTile(
        leading: Icon(j.takeJacket ? Icons.checkroom : Icons.done,
            color: Theme.of(context).colorScheme.primary),
        title: Text(j.takeJacket
            ? (j.jacket != null ? 'Take a jacket' : 'Jacket advice')
            : 'No jacket needed'),
        subtitle: Text(j.reason),
        trailing: j.jacket != null ? ItemThumb(j.jacket!, size: 44) : null,
      ),
    );
  }

  Widget _occasionRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: occasionTags
            .map((o) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(o),
                    selected: _occasion == o,
                    onSelected: (_) {
                      setState(() => _occasion = o);
                      _reshuffleForOccasion();
                    },
                  ),
                ))
            .toList(),
      ),
    );
  }

  void _reshuffleForOccasion() {
    if (_weather == null || _model == null) return;
    final builder =
        OutfitBuilder(model: _model!, closet: _closet, occasion: _occasion);
    setState(() {
      _deck = builder.buildDeck(_weather!.today);
      _deckIndex = 0;
    });
  }

  Widget _deckSection() {
    final theme = Theme.of(context);
    final model = _model!;
    final w = _weather!.today;
    final conf = model.confidence(w);
    final similar = model.similarDayCount(w);

    if (_deck.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const Icon(Icons.checkroom_outlined, size: 40),
              const SizedBox(height: 8),
              Text(
                'Not enough wearable items for a "$_occasion" outfit — check laundry status or add clothes to your closet.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Today\'s picks', style: theme.textTheme.titleLarge),
            const Spacer(),
            IconButton(
                tooltip: 'Shuffle new picks',
                onPressed: _reshuffle,
                icon: const Icon(Icons.shuffle)),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: LinearProgressIndicator(
                  value: conf, minHeight: 6, borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 8),
            Text('${(conf * 100).round()}% confident',
                style: theme.textTheme.labelSmall),
          ],
        ),
        Text(
          similar > 0
              ? 'Based on $similar past day${similar == 1 ? '' : 's'} in similar weather'
              : 'No similar days logged yet — using starter heuristics. Swipe to teach me!',
          style: theme.textTheme.labelSmall,
        ),
        const SizedBox(height: 10),
        if (_deckIndex < _deck.length)
          _SwipeCard(
            key: ValueKey('$_deckIndex-${_deck[_deckIndex].itemIds.join()}'),
            rec: _deck[_deckIndex],
            index: _deckIndex,
            total: _deck.length,
            onSwipe: (liked) => _onSwipe(_deck[_deckIndex], liked),
          )
        else
          _deckDone(),
      ],
    );
  }

  Widget _deckDone() {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(_topLiked != null ? Icons.favorite : Icons.refresh,
                size: 36, color: theme.colorScheme.primary),
            const SizedBox(height: 8),
            Text(
              _topLiked != null
                  ? 'Today\'s outfit — the first one you liked:'
                  : 'No likes this round. Shuffle for new picks!',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            if (_topLiked != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _topLiked!.items.map((i) => ItemChip(i)).toList(),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
                onPressed: _reshuffle,
                icon: const Icon(Icons.shuffle),
                label: const Text('More picks')),
          ],
        ),
      ),
    );
  }

  Widget _fitPhotoButton() {
    return FilledButton.icon(
      icon: const Icon(Icons.photo_camera_outlined),
      label: const Text('Log today\'s fit from a photo'),
      onPressed: () async {
        final source = await showModalBottomSheet<ImageSource>(
          context: context,
          builder: (c) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: const Text('Take a photo'),
                  onTap: () => Navigator.pop(c, ImageSource.camera),
                ),
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Pick from gallery'),
                  onTap: () => Navigator.pop(c, ImageSource.gallery),
                ),
              ],
            ),
          ),
        );
        if (source == null || !mounted) return;
        final picked = await ImagePicker()
            .pickImage(source: source, maxWidth: 1600, imageQuality: 88);
        if (picked == null || !mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => FitLogScreen(
                photoPath: picked.path, weather: _weather!.today),
          ),
        );
        _load();
      },
    );
  }

  Widget _checkinButton() {
    return FilledButton.tonalIcon(
      icon: const Icon(Icons.nightlight_outlined),
      label: const Text('Evening check-in: what did I wear today?'),
      onPressed: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CheckinScreen(
              weather: _weather!.today,
              prefill: _topLiked?.itemIds ?? const [],
            ),
          ),
        );
        _load();
      },
    );
  }
}

/// A draggable outfit card: swipe right = like, left = dislike.
class _SwipeCard extends StatefulWidget {
  final OutfitRec rec;
  final int index;
  final int total;
  final ValueChanged<bool> onSwipe;
  const _SwipeCard({
    super.key,
    required this.rec,
    required this.index,
    required this.total,
    required this.onSwipe,
  });

  @override
  State<_SwipeCard> createState() => _SwipeCardState();
}

class _SwipeCardState extends State<_SwipeCard>
    with SingleTickerProviderStateMixin {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rec = widget.rec;
    final tilt = _dx / 600;
    final likeOpacity = (_dx / 120).clamp(0.0, 1.0);
    final nopeOpacity = (-_dx / 120).clamp(0.0, 1.0);

    return GestureDetector(
      onPanUpdate: (d) => setState(() => _dx += d.delta.dx),
      onPanEnd: (_) {
        if (_dx > 100) {
          widget.onSwipe(true);
        } else if (_dx < -100) {
          widget.onSwipe(false);
        } else {
          setState(() => _dx = 0);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        transform: Matrix4.identity()
          ..translate(_dx)
          ..rotateZ(tilt),
        transformAlignment: Alignment.bottomCenter,
        child: Card(
          elevation: 4,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Outfit ${widget.index + 1} of ${widget.total}',
                        style: theme.textTheme.labelMedium),
                    const Spacer(),
                    Opacity(
                      opacity: likeOpacity,
                      child: const Icon(Icons.favorite, color: Colors.green),
                    ),
                    Opacity(
                      opacity: nopeOpacity,
                      child: const Icon(Icons.close, color: Colors.red),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: rec.items.map((i) => ItemChip(i)).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.local_fire_department,
                        size: 16, color: Colors.deepOrange),
                    Text(' Warmth ${rec.totalWarmth.toStringAsFixed(0)}',
                        style: theme.textTheme.labelMedium),
                  ],
                ),
                const SizedBox(height: 6),
                Text(rec.reason, style: theme.textTheme.bodySmall),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton.outlined(
                      iconSize: 30,
                      color: Colors.red,
                      onPressed: () => widget.onSwipe(false),
                      icon: const Icon(Icons.close),
                    ),
                    Text('swipe or tap', style: theme.textTheme.labelSmall),
                    IconButton.filledTonal(
                      iconSize: 30,
                      color: Colors.green,
                      onPressed: () => widget.onSwipe(true),
                      icon: const Icon(Icons.favorite),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
