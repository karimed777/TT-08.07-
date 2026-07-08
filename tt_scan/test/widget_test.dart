import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tt_scan/main.dart';

void main() {
  testWidgets('Shows login screen when no validator session is stored', (WidgetTester tester) async {
    await tester.pumpWidget(const TtScanApp());
    await tester.pump();

    expect(find.text('Вход для контролёра'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_scanner_rounded), findsOneWidget);
  });
}
