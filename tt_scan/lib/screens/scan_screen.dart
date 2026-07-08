import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/validator_api.dart';
import '../theme/app_theme.dart';

class ScanScreen extends StatefulWidget {
  final ValidatorApi api;
  const ScanScreen({super.key, required this.api});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController();
  bool _busy = false;
  ValidatorScanResult? _result;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy || capture.barcodes.isEmpty) return;
    final code = capture.barcodes.first.rawValue;
    if (code == null || code.isEmpty) return;

    setState(() => _busy = true);
    await _controller.stop();

    ValidatorScanResult result;
    try {
      result = await widget.api.scan(code);
    } catch (_) {
      result = ValidatorScanResult(status: 'not_found');
    }
    if (result.status == 'ok') {
      HapticFeedback.mediumImpact();
      SystemSound.play(SystemSoundType.click);
    } else {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
    }

    if (!mounted) return;
    setState(() => _result = result);

    await Future.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    setState(() {
      _result = null;
      _busy = false;
    });
    await _controller.start();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkBgOverlay,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Сканировать билет'),
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(controller: _controller, onDetect: _onDetect),
            if (_result != null) _ResultOverlay(result: _result!),
          ],
        ),
      ),
    );
  }
}

class _ResultOverlay extends StatelessWidget {
  final ValidatorScanResult result;
  const _ResultOverlay({required this.result});

  @override
  Widget build(BuildContext context) {
    final ok = result.status == 'ok';
    final color = ok ? AppColors.success : AppColors.error;
    final message = switch (result.status) {
      'ok' => 'Билет действителен',
      'already_used' => 'Билет уже использован',
      'not_found' => 'Билет не найден',
      _ => 'Ошибка проверки',
    };

    return Container(
      color: color.withValues(alpha: 0.92),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
              size: 96,
              color: Colors.white,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            if (ok && result.seat != null) ...[
              const SizedBox(height: 12),
              Text(
                result.seat!,
                style: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 18, color: Colors.white),
              ),
            ],
            if (ok && result.holder != null) ...[
              const SizedBox(height: 4),
              Text(
                result.holder!,
                style: const TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 16, color: Colors.white70),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
