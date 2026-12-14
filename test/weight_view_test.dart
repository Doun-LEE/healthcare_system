import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

PlannedExercise _pe(String id, EquipmentType t, {bool oneSide = false}) => PlannedExercise(
      exerciseId: id,
      equipmentType: t,
      restSeconds: 90,
      sets: [SetEntry(targetReps: 10, targetWeight: 80)..completed = true],
    )..oneSide = oneSide;

void main() {
  test('루틴 밖 무게 기준: 한쪽 기준 기구는 반 + "한쪽", 합계 기준은 그대로', () async {
    final store = MemoryStore();
    final hi = _pe('high_row', EquipmentType.highRow);
    final lat = _pe('lat_pulldown', EquipmentType.latPulldown);
    final db = _pe('db_row', EquipmentType.dumbbell);
    final plan = DayPlan(
      id: 'p',
      userId: 'u',
      date: DateTime(2026, 12, 8),
      kind: DayKind.workout,
      focus: [MuscleGroup.back],
      finishedAt: DateTime(2026, 12, 8, 20),
      exercises: [hi, lat, db],
    );
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: '테스트', onboarded: true, splitDays: 3)],
      gyms: [
        Gym(id: 'g', name: 'A', equipment: [
          GymEquipment(id: 'hr', type: EquipmentType.highRow, weightBasis: 'perSide'),
          GymEquipment(id: 'lp', type: EquipmentType.latPulldown),
          GymEquipment(id: 'db', type: EquipmentType.dumbbell),
        ]),
      ],
      plans: [plan],
    ));
    final s = AppState(store);
    await s.load();
    final p = s.myPlans.first;
    expect(s.weightView(p, p.exercises[0]), (0.5, '한쪽')); // 한쪽 기준으로 적는 원판 머신
    expect(s.weightView(p, p.exercises[1]), (1.0, '')); // 합계 기준
    expect(s.weightView(p, p.exercises[2]), (1.0, '')); // 덤벨은 원래 한 손 — 꼬리표 없음
    // 정체기 목록도 같은 기준을 쓴다
    expect(s.weightFactor(p, EquipmentType.highRow, pe: p.exercises[0]), 0.5);
  });
}
