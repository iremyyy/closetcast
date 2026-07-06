#!/usr/bin/env python3
"""Patch the CI-generated android/ scaffolding for ClosetCast.

Run AFTER `flutter create --platforms=android .` and BEFORE `flutter build`.
Idempotent. Fails loudly if an expected anchor is missing so CI surfaces it.

Patches applied:
  1. AndroidManifest.xml — permissions (internet, location, notifications,
     boot), app label "ClosetCast", flutter_local_notifications receivers.
  2. app/build.gradle(.kts) — minSdk 24, multiDex, core-library desugaring
     (required by flutter_local_notifications).
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "android/app/src/main/AndroidManifest.xml"
GRADLE_KTS = ROOT / "android/app/build.gradle.kts"
GRADLE_GROOVY = ROOT / "android/app/build.gradle"

PERMISSIONS = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
"""

RECEIVERS = """        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false"
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
"""


def die(msg: str):
    print(f"patch_android.py: ERROR: {msg}", file=sys.stderr)
    sys.exit(1)


def patch_manifest():
    if not MANIFEST.exists():
        die(f"{MANIFEST} not found — did `flutter create` run?")
    text = MANIFEST.read_text()

    if "android.permission.INTERNET" not in text:
        m = re.search(r"(<manifest[^>]*>\n)", text)
        if not m:
            die("no <manifest> tag found")
        text = text[: m.end()] + PERMISSIONS + text[m.end():]

    text = re.sub(r'android:label="[^"]*"', 'android:label="ClosetCast"', text, count=1)

    if "ScheduledNotificationReceiver" not in text:
        idx = text.rfind("</application>")
        if idx == -1:
            die("no </application> tag found")
        text = text[:idx] + RECEIVERS + text[idx:]

    MANIFEST.write_text(text)
    print("patched AndroidManifest.xml")


def patch_gradle():
    if GRADLE_KTS.exists():
        path, kts = GRADLE_KTS, True
    elif GRADLE_GROOVY.exists():
        path, kts = GRADLE_GROOVY, False
    else:
        die("no app build.gradle(.kts) found")
    text = path.read_text()

    # minSdk 24 (geolocator/ML Kit want >=21; spec says 24)
    text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", text)
    text = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", text)

    # multiDex (ML Kit pushes method count over 64k on minSdk<21-era tooling)
    if "multiDexEnabled" not in text:
        anchor = "minSdk = 24" if "minSdk = 24" in text else "minSdkVersion 24"
        if anchor not in text:
            die("could not find minSdk anchor for multiDex insert")
        text = text.replace(
            anchor,
            anchor + ("\n        multiDexEnabled = true" if kts else "\n        multiDexEnabled true"),
            1,
        )

    # Disable R8 minify/shrink for release. ML Kit + R8 is the most common
    # release-build failure ("Missing classes detected while running R8");
    # for a personal sideloaded app the size win isn't worth the fragility.
    if "isMinifyEnabled" not in text and "minifyEnabled" not in text:
        m = re.search(r"buildTypes\s*\{\s*\n(\s*)release\s*\{", text)
        if m:
            indent = m.group(1) + "    "
            insert = (
                f"\n{indent}isMinifyEnabled = false\n{indent}isShrinkResources = false"
                if kts
                else f"\n{indent}minifyEnabled false\n{indent}shrinkResources false"
            )
            text = text[: m.end()] + insert + text[m.end():]
        else:
            print("WARNING: no buildTypes.release block found; skipping minify patch")

    # Core-library desugaring — required by flutter_local_notifications.
    if "coreLibraryDesugaring" not in text:
        if kts:
            m = re.search(r"compileOptions\s*\{", text)
            if not m:
                die("no compileOptions block in build.gradle.kts")
            text = text[: m.end()] + "\n        isCoreLibraryDesugaringEnabled = true" + text[m.end():]
            dep = 'dependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
        else:
            m = re.search(r"compileOptions\s*\{", text)
            if not m:
                die("no compileOptions block in build.gradle")
            text = text[: m.end()] + "\n        coreLibraryDesugaringEnabled true" + text[m.end():]
            dep = "dependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
        text += "\n" + dep

    path.write_text(text)
    print(f"patched {path.name}")


ROOT_GRADLE_KTS = ROOT / "android/build.gradle.kts"
ROOT_GRADLE_GROOVY = ROOT / "android/build.gradle"

# Force every plugin subproject to compile against a modern SDK. Old plugins
# (e.g. file_picker 8.x) hardcode compileSdk 34 while newer transitive
# androidx/lifecycle deps demand 36+. Reflection avoids compile-time AGP
# class references in the root build script.
SUBPROJECT_FORCE_KTS = """
fun forceCompileSdk(p: Project) {
    val androidExt = p.extensions.findByName("android") ?: return
    try {
        androidExt.javaClass.getMethod("compileSdkVersion", Int::class.java)
            .invoke(androidExt, 36)
    } catch (_: Exception) {}
}
subprojects {
    // Flutter's template eagerly evaluates some subprojects; afterEvaluate
    // throws on those, so branch on evaluation state.
    if (state.executed) forceCompileSdk(this)
    else afterEvaluate { forceCompileSdk(this) }
}
"""

SUBPROJECT_FORCE_GROOVY = """
def forceCompileSdk = { p ->
    if (p.hasProperty("android")) {
        try { p.android.compileSdkVersion 36 } catch (ignored) {}
    }
}
subprojects { sp ->
    if (sp.state.executed) forceCompileSdk(sp)
    else sp.afterEvaluate { forceCompileSdk(it) }
}
"""


def patch_root_gradle():
    if ROOT_GRADLE_KTS.exists():
        path, snippet = ROOT_GRADLE_KTS, SUBPROJECT_FORCE_KTS
    elif ROOT_GRADLE_GROOVY.exists():
        path, snippet = ROOT_GRADLE_GROOVY, SUBPROJECT_FORCE_GROOVY
    else:
        die("no root android build.gradle(.kts) found")
    text = path.read_text()
    if "compileSdkVersion" not in text:
        path.write_text(text + "\n" + snippet)
        print(f"patched root {path.name} (force plugin compileSdk 36)")


def remove_broken_default_test():
    # `flutter create` drops a widget_test.dart referencing MyApp, which we
    # don't have. It would only break `flutter test`, but remove it anyway.
    t = ROOT / "test/widget_test.dart"
    if t.exists() and "MyApp" in t.read_text():
        t.unlink()
        print("removed template widget_test.dart")


if __name__ == "__main__":
    patch_manifest()
    patch_gradle()
    patch_root_gradle()
    remove_broken_default_test()
    print("android patching complete")
