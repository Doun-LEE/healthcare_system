import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:fit_routine/ui/day_plan_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('페이스 풀 선택창: 기구 한 목록 + 손잡이', (t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = (await t.runAsync(() async {
      final store = MemoryStore();
      await store.save(AppData(
        currentUserId: 'u',
        profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
        gyms: [
          Gym(id: 'g', name: 'A', equipment: [
            GymEquipment(id: '1', type: EquipmentType.cableMachine, customName: '뉴텍 케이블 크로스오버'),
            GymEquipment(id: '2', type: EquipmentType.multiStation),
            GymEquipment(id: '3', type: EquipmentType.latPulldown, customName: '뉴텍 온힘 랫풀다운'),
          ])
        ],
      ));
      final s = AppState(store);
      await s.load();
      await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
      final p = s.planOn(s.today)!;
      p.exercises.clear();
      await s.addExercise(p, exerciseById('face_pull')!);
      return s;
    }))!;
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: MaterialApp(
          home: Scaffold(body: Builder(builder: (c) {
        c.watch<AppState>();
        return DayPlanView(plan: s.planOn(s.today)!);
      }))),
    ));
    await t.pump(const Duration(milliseconds: 500));
    final row = find.textContaining('· 로프');
    await t.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(row.first);
    await t.pump();
    await t.tap(row.first);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('어느 기구로 할까요?'), findsOneWidget);
    expect(find.text('뉴텍 케이블 크로스오버'), findsOneWidget);
    expect(find.text('뉴텍 온힘 랫풀다운'), findsNothing);
    expect(find.textContaining('도구 —'), findsNothing);
    await t.tap(find.text('일자 바'));
    await t.pump(const Duration(milliseconds: 500));
    expect(s.planOn(s.today)!.exercises.single.grip, '일자 바');
    expect(find.textContaining('· 일자 바'), findsWidgets);
    await t.pump(const Duration(seconds: 30));
  });
}
