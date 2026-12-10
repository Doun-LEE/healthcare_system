import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:fit_routine/ui/home_screen.dart';
import 'package:fit_routine/ui/stats_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

PlannedExercise _pe(String id, EquipmentType t, double w) => PlannedExercise(
      exerciseId: id,
      equipmentType: t,
      restSeconds: 90,
      sets: [for (var i = 0; i < 3; i++) SetEntry(targetReps: 10, targetWeight: w)..completed = true],
    );

Future<AppState> _app() async {
  final store = MemoryStore();
  final now = DateTime.now();
  final d0 = DateTime(now.year, now.month, now.day);
  final plans = [
    for (var k = 1; k <= 40; k += 2)
      DayPlan(
        id: 'p$k',
        userId: 'u',
        date: d0.subtract(Duration(days: k)),
        kind: DayKind.workout,
        focus: [MuscleGroup.chest],
        finishedAt: d0.subtract(Duration(days: k)),
        exercises: [_pe('bb_bench', EquipmentType.barbell, 60.0 + (40 - k)), _pe('lat_pulldown', EquipmentType.latPulldown, 50)],
      )..rpe = 6,
  ];
  await store.save(AppData(
    currentUserId: 'u',
    profiles: [UserProfile(id: 'u', name: '테스트', onboarded: true, splitDays: 3)],
    gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
    plans: plans,
  ));
  final s = AppState(store);
  await s.load();
  return s;
}

void main() {
  for (final size in const [Size(360, 780), Size(430, 930)]) {
    testWidgets('홈·기록 화면이 기록 있는 상태로 넘침 없이 그려진다 ${size.width}', (tester) async {
      final s = await tester.runAsync(_app);
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Future<void> show(Widget w) async {
        await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(value: s!, child: MaterialApp(home: w)));
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      }

      await show(HomeScreen(onGoToTab: (_) {}));
      expect(find.text('이번 주'), findsOneWidget);
      await show(const StatsScreen());
      expect(find.text('운동한 날'), findsOneWidget);
      await tester.tap(find.text('올해'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('이번 주'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  }
}
