import 'package:flutter/material.dart';

import 'services/background.dart';
import 'services/export.dart';
import 'services/notifications.dart';
import 'ui/home_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  await NotificationService.scheduleAll();
  await registerBackgroundTasks(); // rain-change alerts (best-effort)
  runApp(const ClosetCastApp());
  AutoBackup.maybeRun(); // weekly silent backup, off the critical path
}

class ClosetCastApp extends StatelessWidget {
  const ClosetCastApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF6750A4);
    return MaterialApp(
      title: 'ClosetCast',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme:
            ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: const HomeShell(),
    );
  }
}
