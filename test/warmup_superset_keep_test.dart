import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

PlannedExercise _warm(String id) => PlannedExercise(
      exerciseId: id,
      equipmentType: EquipmentType.barbell,
      restSeconds: 30,
      warmup: true,
      sets: [SetEntry(targetReps: 12, targetWeight: 20), SetEntry(targetReps: 12, targetWeight: 20)],
    );

void main() {
  test('슈퍼세트로 묶은 워밍업은 무겁게 해도 운동 중엔 그대로, 끝낼 때 본세트로', () async {
    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: '나', onboarded: true, splitDays: 3)],
      gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
    ));
    final s = AppState(store);
    await s.load();
    final plan = (await s.regenerateDay(s.today))!;
    final a = _warm('bb_bench'), b = _warm('bb_row');
    plan.exercises
      ..removeWhere((e) => e.warmup)
      ..insertAll(0, [a, b]);
    await s.linkSuperset(plan, a);
    expect(a.superset, isNotNull);
    expect(b.superset, a.superset);

    // 첫 운동 1세트를 아주 무겁게.
    a.sets[0].doneWeight = 200;
    await s.toggleSet(plan, a, 0);
    b.sets[0].doneWeight = 200;
    await s.toggleSet(plan, b, 0);
    a.sets[1].doneWeight = 200;
    await s.toggleSet(plan, a, 1);
    b.sets[1].doneWeight = 200;
    await s.toggleSet(plan, b, 1);

    expect(plan.exercises.take(2), [a, b], reason: '순서 그대로');
    expect(a.warmup && b.warmup, isTrue, reason: '워밍업 그대로');
    expect(b.superset, a.superset, reason: '슈퍼세트 그대로');
    expect(s.currentUser!.warmupWeights['bb_bench'], isNot(200), reason: '아직 워밍업 무게로 배우지 않음');

    await s.finishDay(plan);
    final done = s.planOn(s.today)!;
    expect(done.exercises.where((e) => e.exerciseId == 'bb_bench').every((e) => !e.warmup), isTrue,
        reason: '끝낼 때 본세트로 옮김');
    expect(s.currentUser!.warmupWeights['bb_bench'], isNot(200));
  });
}
