import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/ui/widgets/workout_card.dart';

void main() {
  PlannedExercise pe(String id, EquipmentType t, List<(double, int)> sets) => PlannedExercise(
        exerciseId: id,
        equipmentType: t,
        restSeconds: 90,
        sets: [
          for (final (w, r) in sets)
            SetEntry(targetReps: r, targetWeight: w)
              ..completed = true
              ..doneReps = r
              ..doneWeight = w,
        ],
      );

  testWidgets('완료 카드: 긴 이름·세트 많은 날도 넘침 없이 그려지고 최고 기록을 보여준다', (tester) async {
    final plan = DayPlan(
      id: 'p1',
      userId: 'u1',
      date: DateTime(2026, 10, 25),
      kind: DayKind.workout,
      focus: [MuscleGroup.legs, MuscleGroup.chest, MuscleGroup.back],
      title: '전신',
      finishedAt: DateTime(2026, 10, 25, 20),
      exercises: [
        pe('stairs', EquipmentType.stairClimber, [(0, 20)]),
        pe('bb_squat', EquipmentType.squatRack, [(60, 10), (110, 6), (140, 1), (120, 3)]),
        pe('deadlift', EquipmentType.barbell, [(100, 6), (120, 4), (100, 8)]),
        pe('db_bench', EquipmentType.dumbbell, [(32, 10), (36, 10), (40, 8)]),
        pe('hammer_chest', EquipmentType.chestPressPlateLoaded, [(30, 12), (40, 10), (35, 12)]),
        pe('monster_glute', EquipmentType.monsterGlute, [(5, 20), (5, 20), (10, 15)]),
        pe('db_pullover', EquipmentType.dumbbell, [(50, 12), (50, 12), (50, 12)]),
        pe('hanging_leg_raise', EquipmentType.pullUpBar, [(0, 30), (0, 25), (0, 20), (0, 15)]),
      ],
    )..rpe = 6;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(
            child: WorkoutSummaryCard(plan: plan, userName: '이도운', equipmentLabel: (e) => '렉스코 ${e.equipmentType.label}'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull); // RenderFlex overflow 등 없음
    expect(find.text('전신·유산소'), findsOneWidget); // 유산소(천국의 계단)가 들어 있으면 제목에도 보인다
    expect(find.text('100%'), findsOneWidget); // 수행률 링
    expect(find.textContaining('체감 6/10'), findsOneWidget);
    // 최고 기록(140kg × 1)은 그 운동 타일에 🏆와 함께 강조
    expect(find.text('🏆'), findsOneWidget);
    expect(find.textContaining('140×1', findRichText: true), findsOneWidget);
    // 9:16 한 장(스크롤 없음)
    expect(tester.getSize(find.byType(WorkoutSummaryCard)).aspectRatio, closeTo(9 / 16, 0.01));
    // 세트가 이름 아래 줄로 내려가 잘리지 않는다(같은 세트 묶기 포함)
    expect(find.textContaining('50×12\u2009×3', findRichText: true), findsOneWidget);
  });

  testWidgets('완료 카드: 한쪽 기준으로 적는 기구는 한쪽 무게와 "한쪽"으로 보여 준다', (tester) async {
    final plan = DayPlan(
      id: 'p2',
      userId: 'u1',
      date: DateTime(2026, 12, 8),
      kind: DayKind.workout,
      focus: [MuscleGroup.back],
      title: '당기기',
      finishedAt: DateTime(2026, 12, 8, 20),
      exercises: [
        pe('high_row', EquipmentType.highRow, [(80, 12), (80, 12), (85, 10)]),
        pe('lat_pulldown', EquipmentType.latPulldown, [(60, 12), (70, 10)]),
      ],
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(
            child: WorkoutSummaryCard(
              plan: plan,
              userName: '이도운',
              weightView: (e) => e.exerciseId == 'high_row' ? (0.5, '한쪽') : (1.0, ''),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // 하이 로우: 합계 80·85kg → 한쪽 40·42.5kg, 앞에 '한쪽'
    expect(find.textContaining('한쪽 40×12', findRichText: true), findsOneWidget);
    expect(find.textContaining('42.5×10', findRichText: true), findsOneWidget);
    expect(find.text('42.5kg'), findsOneWidget); // 오른쪽 큰 숫자도 한쪽 기준
    // 합계 기준 기구는 그대로, '한쪽'은 그 운동에만
    expect(find.textContaining('70×10', findRichText: true), findsOneWidget);
    expect(find.textContaining('한쪽', findRichText: true), findsOneWidget);
    // 🏆는 보이는 무게가 가장 큰 랫풀다운(70) — 한쪽 42.5 가 아니라
    expect(find.text('🏆'), findsOneWidget);
    // 볼륨은 실제 든 합계 그대로: 80×12×2 + 85×10 + 60×12 + 70×10 = 4190kg → 4.2t
    expect(find.textContaining('4.2', findRichText: true), findsOneWidget);
  });
}
