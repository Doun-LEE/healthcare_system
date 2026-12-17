import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:fit_routine/ui/gym_screen.dart';
import 'package:fit_routine/ui/home_screen.dart';
import 'package:fit_routine/ui/profile_screen.dart';
import 'package:fit_routine/ui/stats_screen.dart';
import 'package:fit_routine/ui/today_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

PlannedExercise _pe(String id, EquipmentType t, double w) => PlannedExercise(
  exerciseId: id,
  equipmentType: t,
  restSeconds: 90,
  sets: [for (var i = 0; i < 3; i++) SetEntry(targetReps: 10, targetWeight: w)..completed = true],
);

/// [first]: 가장 최근 운동한 날이 며칠 전인지(0이면 오늘 끝낸 날).
Future<AppState> _app({int days = 40, int first = 1}) async {
  final store = MemoryStore();
  final now = DateTime.now();
  final d0 = DateTime(now.year, now.month, now.day);
  final plans = [
    for (var k = first; k <= days; k += 2)
      DayPlan(
        id: 'p$k',
        userId: 'u',
        date: d0.subtract(Duration(days: k)),
        kind: DayKind.workout,
        focus: [MuscleGroup.chest],
        finishedAt: d0.subtract(Duration(days: k)),
        exercises: [_pe('bb_bench', EquipmentType.barbell, 60.0 + (days - k) * 0.5), _pe('lat_pulldown', EquipmentType.latPulldown, 50)],
      )..rpe = 6,
  ];
  await store.save(
    AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: '테스트', onboarded: true, splitDays: 3)],
      gyms: [
        Gym(
          id: 'g',
          name: 'A',
          equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)],
        ),
      ],
      plans: plans,
    ),
  );
  final s = AppState(store);
  await s.load();
  return s;
}

void main() {
  testWidgets('주간 세션 수: 주가 많아도(올해) 글자가 꺾이지 않고 옆으로 민다', (tester) async {
    final s = await tester.runAsync(() => _app(days: 330));
    tester.view.physicalSize = const Size(360, 780) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: s!,
        child: const MaterialApp(home: StatsScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('올해'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('주간 세션 수'), 300, scrollable: find.byType(Scrollable).first);
    final card = find.ancestor(of: find.text('주간 세션 수'), matching: find.byType(Card)).first;
    // 한 주 칸의 글자는 모두 한 줄(세로로 꺾이면 높이가 두 줄 이상이 된다)
    final labels = tester.widgetList<Text>(find.descendant(of: card, matching: find.byType(Text))).where((t) => t.softWrap == false);
    expect(labels, isNotEmpty);
    final now = DateTime.now();
    if (now.difference(DateTime(now.year, 1, 1)).inDays > 90) {
      // 주가 화면 너비보다 많으면 옆으로 미는 목록
      expect(
        find.descendant(of: card, matching: find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal && w.reverse)),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  // first 0: 오늘 이미 운동을 끝낸 날(CI는 UTC라 새벽 4시 전이면 '오늘'이 어제가 돼 이 상태가 된다).
  for (final first in const [1, 0]) {
    testWidgets('내 정보 버튼: 동그라미 아래 글자가 늘 보이고(좁은 폰·큰 글자에도 넘침 없이) 누르면 내 정보 화면 · 최근 운동 $first일 전', (tester) async {
      final s = await tester.runAsync(() => _app(first: first));
      tester.view.physicalSize = const Size(320, 640) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      for (final w in <Widget>[HomeScreen(onGoToTab: (_) {}), const TodayScreen(), const GymScreen(), const StatsScreen()]) {
        await tester.pumpWidget(
          ChangeNotifierProvider<AppState>.value(
            value: s!,
            child: MaterialApp(
              builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.4)),
                child: child!,
              ),
              home: w,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: '${w.runtimeType}');
        final label = find.descendant(of: find.byType(AppBar), matching: find.text('내 정보'));
        expect(label, findsOneWidget, reason: '${w.runtimeType}');
        // 앱바 안에 다 들어가고(잘리지 않음) 한 줄
        final bar = tester.getRect(find.byType(AppBar));
        final r = tester.getRect(label);
        expect(r.bottom <= bar.bottom && r.right <= bar.right, isTrue, reason: '${w.runtimeType} $r in $bar');
        expect(r.height < 20, isTrue);
      }
      await tester.tap(find.descendant(of: find.byType(AppBar), matching: find.text('내 정보')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ProfileScreen), findsOneWidget);
    });
  }

  for (final size in const [Size(360, 780), Size(430, 930)]) {
    testWidgets('홈·기록 화면이 기록 있는 상태로 넘침 없이 그려진다 ${size.width}', (tester) async {
      final s = await tester.runAsync(_app);
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Future<void> show(Widget w) async {
        await tester.pumpWidget(
          ChangeNotifierProvider<AppState>.value(
            value: s!,
            child: MaterialApp(home: w),
          ),
        );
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
