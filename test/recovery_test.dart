import 'package:fit_routine/data/body_model.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/muscle_stats.dart';
import 'package:fit_routine/engine/recovery.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

DayPlan _chest(DateTime end) => DayPlan(
      id: 'p', userId: 'u', date: DateTime(end.year, end.month, end.day), kind: DayKind.workout,
      focus: const [MuscleGroup.chest], title: '가슴', finishedAt: end, endedAt: end,
      exercises: [
        PlannedExercise(exerciseId: 'bb_bench', equipmentType: EquipmentType.barbell, restSeconds: 120, sets: [
          SetEntry(targetReps: 10, targetWeight: 60, completed: true),
        ]),
      ],
    );

int _chestPct(List<DayPlan> plans, UserProfile u, DateTime now) =>
    MuscleRecovery.compute(plans, now: now, user: u).where((r) => r.muscle.group == MuscleGroup.chest).map((r) => r.percent).reduce((a, b) => a < b ? a : b);

void main() {
  test('나이·성별·경력에 따라 회복 시간이 달라진다', () {
    final young = UserProfile(id: 'a', name: 'a')..age = 22;
    final old = UserProfile(id: 'b', name: 'b')..age = 52;
    final woman = UserProfile(id: 'c', name: 'c', sex: Sex.female)..age = 30;
    final man = UserProfile(id: 'd', name: 'd')..age = 30;
    expect(recoveryHoursFor(MuscleGroup.legs, old), greaterThan(recoveryHoursFor(MuscleGroup.legs, young)));
    expect(recoveryHoursFor(MuscleGroup.chest, woman), lessThan(recoveryHoursFor(MuscleGroup.chest, man)));
    man.level = TrainingLevel.advanced;
    expect(recoveryHoursFor(MuscleGroup.legs, man), greaterThan(72));
    expect(recoveryHoursFor(MuscleGroup.abs, old), restRules[MuscleGroup.abs]!.recoveryHours);
  });

  test('회복 시간이 지나면 묻고, 뻐근하다고 하면 회복률이 다시 내려가고 나중에 또 묻는다', () {
    final u = UserProfile(id: 'u', name: 'a')..age = 30;
    final end = DateTime(2026, 12, 1, 20);
    final plans = [_chest(end)];
    final need = recoveryHoursFor(MuscleGroup.chest, u);

    expect(pendingRecoveryCheck(plans, u, now: end.add(const Duration(hours: 24))), isNull);
    final now = end.add(Duration(minutes: (need * 60).round() + 60));
    final c = pendingRecoveryCheck(plans, u, now: now);
    expect(c?.group, MuscleGroup.chest);
    expect(_chestPct(plans, u, now), 100);

    // '아직 뻐근해요'
    u.recoveryAsked['chest'] = now;
    u.recoveryAdjust['chest'] = RecoveryFeel.sore.factor;
    expect(_chestPct(plans, u, now), lessThan(100));
    expect(pendingRecoveryCheck(plans, u, now: now), isNull);
    final later = end.add(Duration(minutes: (recoveryHoursFor(MuscleGroup.chest, u) * 60).round() + 30));
    expect(pendingRecoveryCheck(plans, u, now: later)?.group, MuscleGroup.chest);

    // 저장했다 불러와도 그대로
    final back = UserProfile.fromJson(u.toJson());
    expect(back.recoveryAdjust['chest'], closeTo(1.15, 0.001));
    expect(back.recoveryAsked['chest'], now);
  });

  test('너무 오래 지난 운동은 묻지 않는다', () {
    final u = UserProfile(id: 'u', name: 'a')..age = 30;
    final end = DateTime(2026, 12, 1, 20);
    expect(pendingRecoveryCheck([_chest(end)], u, now: end.add(const Duration(days: 6))), isNull);
  });

  test('유산소(마운틴 클라이머 머신)는 광배·어깨를 지치게 하지 않고, 보조근은 60%부터', () {
    final now = DateTime(2026, 12, 15, 21);
    PlannedExercise pe(String id) => PlannedExercise(exerciseId: id, equipmentType: EquipmentType.bodyweight, restSeconds: 0,
        sets: [SetEntry(targetReps: 10, targetWeight: 0, completed: true)]);
    final p = DayPlan(id: 'a', userId: 'u', date: DateTime(2026, 12, 15), kind: DayKind.workout, focus: const [MuscleGroup.abs],
        finishedAt: now, exercises: [pe('versa'), pe('plank')]);
    final rs = {for (final r in MuscleRecovery.compute([p], now: now)) r.muscle: r.percent};
    expect(rs[Muscle.lats], 100);
    expect(rs[Muscle.deltSide], 100);
    expect(rs[Muscle.deltFront], greaterThanOrEqualTo(60)); // 플랭크 보조
    expect(rs[Muscle.absUpper], lessThan(10)); // 플랭크 주동근은 방금 운동
  });
}
