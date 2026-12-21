import 'package:flutter/material.dart';

import '../screens/menu_screens.dart';

class TempleEscapeApp extends StatelessWidget {
  const TempleEscapeApp({super.key, required this.services});
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Temple Escape: Lost Relic',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2E7D32),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: SplashScreen(services: services),
    );
  }
}
