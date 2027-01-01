import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'common.dart';
import 'data.dart';
import 'db_stub.dart' if (dart.library.js_interop) 'db_web.dart';
import 'home.dart';

const appVersion = '1.5.1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  setupDatabase();
  if (!kIsWeb) {
    try {
      await notifications.initialize(const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      await notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }
  runApp(MaterialApp(
    title: '내차수첩',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
          seedColor: accent, primary: accent, surface: bg),
      scaffoldBackgroundColor: bg,
      appBarTheme: const AppBarTheme(
          backgroundColor: bg,
          foregroundColor: ink,
          surfaceTintColor: bg,
          titleTextStyle: TextStyle(
              color: ink, fontSize: 20, fontWeight: FontWeight.w800)),
    ),
    home: const HomeScreen(),
  ));
}

