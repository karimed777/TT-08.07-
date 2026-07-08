import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/session.dart';
import '../services/validator_api.dart';
import '../services/validator_realtime.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';
import 'scan_screen.dart';

class HomeScreen extends StatefulWidget {
  final ValidatorApi api;
  const HomeScreen({super.key, required this.api});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ValidatorStats? _stats;
  ValidatorRealtime? _realtime;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadStats();
    _connectRealtime();
  }

  @override
  void dispose() {
    _realtime?.close();
    super.dispose();
  }

  Future<void> _loadStats() async {
    try {
      final stats = await widget.api.fetchStats();
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _connectRealtime() {
    final token = ValidatorSession.instance.token;
    if (token == null) return;
    _realtime = ValidatorRealtime(baseUrl: widget.api.baseUrl, authToken: token);
    _realtime!.stats.listen((stats) {
      if (!mounted) return;
      setState(() => _stats = stats);
    });
  }

  Future<void> _logout() async {
    await ValidatorSession.instance.signOut();
    widget.api.authToken = null;
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => LoginScreen(api: widget.api)),
      (_) => false,
    );
  }

  Future<void> _openScan() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ScanScreen(api: widget.api)),
    );
    _loadStats();
  }

  @override
  Widget build(BuildContext context) {
    final session = ValidatorSession.instance;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightBgOverlay,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(session.eventTitle ?? 'Мероприятие'),
          actions: [
            IconButton(
              icon: const Icon(Icons.logout_rounded),
              onPressed: _logout,
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              children: [
                Text(
                  session.displayName ?? '',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontSize: 14,
                    color: AppColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: _loading
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: _Counter(
                                  emoji: '✅',
                                  label: 'Прошло',
                                  value: _stats?.scanned ?? 0,
                                  color: AppColors.success,
                                ),
                              ),
                              Container(width: 1, height: 48, color: AppColors.divider),
                              Expanded(
                                child: _Counter(
                                  emoji: '🎟',
                                  label: 'Осталось',
                                  value: _stats?.remaining ?? 0,
                                  color: AppColors.indigo,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const Spacer(),
                SizedBox(
                  height: 64,
                  child: ElevatedButton.icon(
                    onPressed: _openScan,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Сканировать билет'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Counter extends StatelessWidget {
  final String emoji;
  final String label;
  final int value;
  final Color color;

  const _Counter({
    required this.emoji,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          '$emoji $value',
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 13,
            color: AppColors.inkSecondary,
          ),
        ),
      ],
    );
  }
}
