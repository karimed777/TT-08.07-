import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/session.dart';
import 'services/validator_api.dart';
import 'theme/app_theme.dart';

/// Тот же C# / .NET backend, что и у покупательского приложения.
/// Для реального телефона в той же Wi-Fi — IP компьютера с backend
/// (не localhost — на телефоне localhost означает сам телефон).
/// Для Android-эмулятора используй http://10.0.2.2:5000.
const String kApiBaseUrl = 'http://192.168.0.130:5000';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ValidatorSession.instance.load();
  runApp(const TtScanApp());
}

class TtScanApp extends StatelessWidget {
  const TtScanApp({super.key});

  @override
  Widget build(BuildContext context) {
    final api = ValidatorApi(baseUrl: kApiBaseUrl, authToken: ValidatorSession.instance.token);
    final start = ValidatorSession.instance.isLoggedIn
        ? HomeScreen(api: api)
        : LoginScreen(api: api);

    return MaterialApp(
      title: 'TT Scan',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: start,
    );
  }
}
