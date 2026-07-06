# ClosetCast 👕⛅

A private, offline-first Android app that learns what **you** like to wear in
different weather. Your closet, the day's forecast, five outfit picks to swipe
through, and an evening "how did it feel?" check-in that makes tomorrow's
picks smarter.

No login. No backend. No tracking. The only network call is the free
[Open-Meteo](https://open-meteo.com) weather API (no key required).

## How it works

### Daily loop
1. **Morning notification** → open the app, see today's weather (temperature,
   feels-like, humidity, rain probability + amount, wind, UV, cloud cover,
   hourly range) and a **jacket verdict** ("Take your waterproof shell:
   18°C feels-like, 70% rain chance — it's waterproof").
2. **Swipe deck**: ~5 meaningfully different outfits built only from your
   closet. Swipe right = like, left = nope. Every swipe is a training signal.
3. **Evening notification** → log what you actually wore (pre-filled with the
   outfit you liked, so it's one tap) and rate comfort: too cold ↔ too warm,
   plus flags (got rained on / wind was an issue / jacket unnecessary /
   needed more layers).

### The learning engine (`lib/ml/`)
No big training set needed — it improves with every single interaction:

- Each day's weather becomes a **normalized feature vector**
  (feels-like temp dominates; humidity, rain prob/amount, wind, UV, cloud).
- **Weighted k-nearest-neighbours** over your past wear logs and swipe logs,
  weighted by weather similarity × recency (half-life ≈ 3 months).
- **Comfort feedback** shifts the target outfit warmth for that kind of
  weather: "too cold" → +1–2 warmth next time, "jacket unnecessary" → −0.5,
  etc. (explicit update rules, commented in `engine.dart`).
- **"Got rained on"** lowers your personal rain-probability threshold for
  recommending waterproof outerwear; carrying a waterproof on a dry day
  nudges it back up.
- **Wind sensitivity** is learned from whether windy days skewed cold for you.
- **Swipes** teach item preference and pair affinity per weather type.
- **Cold start**: transparent heuristics (≈30°C → warmth 3.5, 0°C → 13.5;
  rain>45% → waterproof) that fade as real data accumulates. A confidence bar
  and "based on N similar past days" line show how much is learned vs. default.

### Other features
- **Closet** with photos, on-device **auto-tagging** (Google ML Kit image
  labeling + dominant-color extraction — all offline, suggestions always
  editable, saving never blocked).
- **Starter wardrobe** seeded on first launch (marked "sample", fully
  editable/deletable) so recommendations work from minute one.
- Laundry toggle, occasion filters (casual/work/gym/going-out/formal),
- **History** of days, **Stats** (most worn / never worn), **Trip packing
  mode** (destination + dates → forecast → packing list from your closet),
- **JSON export/import** of everything.

## Project layout
```
lib/
  data/      models, sqflite DB, starter-wardrobe seed
  services/  Open-Meteo client + cache, notifications, ML Kit auto-tag, backup
  ml/        learning engine (kNN + comfort model) and outfit builder
  ui/        Material 3 screens: today/swipe deck, closet, check-in,
             history, stats, trip, settings
tool/        patch_android.py — injects permissions/desugaring into the
             CI-generated android/ scaffolding
.github/     workflows/build-apk.yml — builds the APK on every push
```
The `android/` folder is intentionally **not** committed: CI regenerates it
with `flutter create` using the same Flutter version it builds with, then
`tool/patch_android.py` applies the needed tweaks. This keeps the repo tiny
and immune to Gradle version drift.

## Getting the APK (no local Android setup needed)
1. Push this repo to GitHub (`main` branch).
2. GitHub → **Actions** tab → the **Build APK** workflow runs automatically
   (~10 min the first time).
3. Open the finished run → **Artifacts** → download **ClosetCast-release-apk**
   → unzip → `app-release.apk`.

### Building locally instead
```bash
flutter create --platforms=android --project-name closetcast --org dev.closetcast .
python3 tool/patch_android.py
flutter pub get
flutter build apk --release        # or --debug
# → build/app/outputs/flutter-apk/app-release.apk
```

## Installing on a Xiaomi phone (MIUI / HyperOS)
1. Copy `app-release.apk` to the phone (USB, Google Drive, or just download
   the artifact on the phone directly).
2. Tap the APK in your file manager. When prompted, allow the file manager to
   **install unknown apps** (Settings → Apps → Manage apps → [your file
   manager] → Install unknown apps).
3. If MIUI shows a "risk" warning for unsigned/sideloaded apps, tap
   **More details → Install anyway**.
4. **Important for notifications** — MIUI/HyperOS aggressively kills
   background apps. After installing:
   - Settings → Apps → Manage apps → ClosetCast → enable **Autostart**
   - Same screen → Battery saver → **No restrictions**
   - Allow the notification permission when the app asks.
5. On first launch, allow location (or set your city manually in Settings).

## Privacy
Everything lives in a local SQLite database and app-private photo storage.
Export a JSON backup any time from Settings; import it after a reinstall or
on a new phone.
