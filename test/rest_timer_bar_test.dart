import 'package:fit_routine/ui/widgets/rest_timer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('휴식 타이머: 시트를 내려도 아래 막대로 남고, 누르면 다시 크게', (tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: RestTimer.navKey,
      builder: (c, child) => Stack(children: [child!, const Positioned(left: 0, right: 0, bottom: 0, child: RestTimerBar())]),
      home: const Scaffold(body: Text('홈')),
    ));
    final t = RestTimer.instance;
    t.start(90, sound: false);
    await tester.pump();
    expect(find.textContaining('휴식 1:30'), findsOneWidget);
    await tester.tap(find.textContaining('휴식 1:30'));
    await tester.pumpAndSettle();
    expect(find.text('휴식 중'), findsOneWidget);
    expect(find.textContaining('휴식 1:'), findsNothing, reason: '시트가 떠 있으면 막대는 숨김');
    // 시트를 내린다(바깥 누르기).
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('휴식 중'), findsNothing);
    expect(find.textContaining('휴식 1:'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(t.running, isFalse);
    expect(find.textContaining('휴식 1:'), findsNothing);
  });
}
