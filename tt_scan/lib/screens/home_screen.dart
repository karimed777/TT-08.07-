import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/local_peer_sync.dart';
import '../services/offline_store.dart';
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
  LocalPeerSync? _peerSync;
  bool _loading = true;
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    _loadStats();
    _connectRealtime();
    _initOffline();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    OfflineStore.instance.removeListener(_onStoreChanged);
    _realtime?.close();
    _peerSync?.close();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initOffline() async {
    final store = OfflineStore.instance;
    store.addListener(_onStoreChanged);
    await store.load();
    // Обновляем офлайн-кэш при каждом заходе (best-effort, сети может не быть).
    try {
      await store.refreshManifest(widget.api);
    } catch (_) {}

    // Обмен сканами с другими контролёрами того же мероприятия по локальной
    // Wi-Fi (без интернета) — резко сокращает окно двойного прохода между
    // устройствами, пока онлайн-синк ещё не прошёл.
    final session = ValidatorSession.instance;
    if (session.eventId != null && session.validatorId != null) {
      _peerSync = LocalPeerSync(
        eventId: session.eventId!,
        validatorId: session.validatorId!,
        store: store,
      );
      await _peerSync!.start();
    }

    // Каждые 5 сек пробуем вытолкнуть очередь офлайн-сканов на сервер.
    _syncTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (store.pendingCount == 0) return;
      final synced = await store.syncPending(widget.api);
      if (synced != null && synced > 0) _loadStats();
    });
  }

  Future<void> _syncNow() async {
    final synced = await OfflineStore.instance.syncPending(widget.api);
    if (!mounted) return;
    if (synced == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Нет сети — попробуем позже автоматически.')),
      );
    } else {
      _loadStats();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Синхронизировано сканов: $synced')),
      );
    }
  }

  // Билеты, купленные после того, как манифест был скачан, в кэше не
  // появятся сами — нужно обновить вручную, пока есть сеть.
  Future<void> _refreshManifest() async {
    try {
      await OfflineStore.instance.refreshManifest(widget.api);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Список билетов обновлён.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Нет сети — не удалось обновить список билетов.')),
      );
    }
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
    await OfflineStore.instance.clear();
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
      MaterialPageRoute(builder: (_) => ScanScreen(api: widget.api, peerSync: _peerSync)),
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
                const SizedBox(height: AppSpacing.md),
                _OfflineCard(onSync: _syncNow, onRefreshManifest: _refreshManifest),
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

/// Карточка офлайн-режима: состояние кэша билетов + несинхронизированные сканы.
class _OfflineCard extends StatelessWidget {
  final VoidCallback onSync;
  final VoidCallback onRefreshManifest;
  const _OfflineCard({required this.onSync, required this.onRefreshManifest});

  @override
  Widget build(BuildContext context) {
    final store = OfflineStore.instance;
    final at = store.fetchedAt;
    final cacheLabel = store.hasManifest
        ? 'Офлайн-кэш загружен${at != null ? ' · ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}' : ''}'
        : 'Офлайн-кэш не загружен';
    final pending = store.pendingCount;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        child: Row(
          children: [
            Icon(
              store.hasManifest ? Icons.offline_pin_rounded : Icons.cloud_off_rounded,
              color: store.hasManifest ? AppColors.success : AppColors.inkSecondary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cacheLabel,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontSize: 13,
                      color: AppColors.inkSecondary,
                    ),
                  ),
                  if (pending > 0)
                    Text(
                      'Не синхронизировано: $pending',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.error,
                      ),
                    ),
                ],
              ),
            ),
            if (pending > 0)
              TextButton(onPressed: onSync, child: const Text('Синк')),
            IconButton(
              icon: const Icon(Icons.refresh_rounded, size: 20),
              tooltip: 'Обновить список билетов',
              onPressed: onRefreshManifest,
            ),
          ],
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
