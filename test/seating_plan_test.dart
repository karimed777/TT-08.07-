import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:telcell_tickets/models/event.dart';
import 'package:telcell_tickets/screens/seating_plan_screen.dart';
import 'package:telcell_tickets/services/tickets_api.dart';

/// Диагностика экрана выбора мест: рендер, тап по креслу, кнопка «назад».
void main() {
  Future<void> openSeating(WidgetTester tester) async {
    final layout = MockSeating.build('e1');
    final event = MockData.events.first;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => SeatingPlanScreen(event: event, layout: layout),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('экран схемы рендерится без ошибок', (tester) async {
    await openSeating(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Партер'), findsOneWidget);
    expect(find.text('Балкон'), findsOneWidget);
    expect(find.textContaining('Выбрано:'), findsOneWidget);
    // Холст с креслами есть
    expect(find.byType(InteractiveViewer), findsWidgets);

    // назад
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget); // вернулись
    expect(tester.takeException(), isNull);
  });

  testWidgets('тап по креслу открывает bottomSheet', (tester) async {
    await openSeating(tester);

    // Тапаем сеткой точек вокруг центра холста (блок Standard 5×8) —
    // хотя бы одна должна попасть в кресло и открыть bottomSheet.
    final viewer = find.byType(InteractiveViewer).first;
    final center = tester.getCenter(viewer);
    var opened = false;
    for (final off in const [
      Offset.zero, Offset(14, 0), Offset(-14, 0),
      Offset(14, 14), Offset(-14, 14), Offset(0, 26), Offset(0, -26),
    ]) {
      await tester.tapAt(center + off);
      await tester.pumpAndSettle();
      if (find.textContaining('Ряд').evaluate().isNotEmpty) {
        opened = true;
        break;
      }
    }
    expect(tester.takeException(), isNull);
    expect(opened, isTrue, reason: 'тап по креслу должен открывать bottomSheet');

    // Уходим с экрана, чтобы закрыть таймеры.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpAndSettle();
  });
}
