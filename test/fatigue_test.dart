import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/fatigue.dart';
import 'package:fit_routine/engine/set_advice.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('가슴 프레스 뒤 숄더 프레스는 조금 덜고, 관계없는 운동은 그대로', () {
    final bench = exerciseById('bb_bench')!;
    final ohp = exerciseCatalog.firstWhere((e) => e.group == MuscleGroup.shoulder && e.compound && e.loadType != LoadType.bodyweight);
    final legExt = exerciseCatalog.firstWhere((e) => e.group == MuscleGroup.legs && !e.compound && e.loadType != LoadType.bodyweight);
    expect(Fatigue.percent(ohp, [(bench, 3)]), greaterThan(0));
    expect(Fatigue.percent(legExt, [(bench, 3)]), 0);
    expect(Fatigue.percent(ohp, [(bench, 3), (bench, 3), (bench, 3), (bench, 3), (bench, 3), (bench, 3)]), lessThanOrEqualTo(15));
  });

  test('체크한 운동 기준으로 남은 운동 무게를 덜고, 체크를 풀면 원래대로', () async {
    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
      gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
    ));
    final s = AppState(store);
    await s.load();
    await s.changeDayFocus(s.today, [MuscleGroup.chest], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    final main = p.exercises.where((e) => !e.warmup && e.sets.any((x) => x.targetWeight > 0)).toList();
    expect(main.length, greaterThanOrEqualTo(2));
    final first = main.first, second = main[1];
    final before = second.sets.map((x) => x.targetWeight).toList();
    for (var i = 0; i < first.sets.length; i++) {
      await s.toggleSet(p, first, i);
    }
    expect(second.fatiguePct, greaterThan(0));
    expect(second.sets.first.targetWeight, lessThanOrEqualTo(before.first));
    for (var i = 0; i < first.sets.length; i++) {
      await s.toggleSet(p, first, i);
    }
    expect(second.fatiguePct, 0);
    expect(second.sets.map((x) => x.targetWeight).toList(), before);
  });

  test('다음 세트가 이미 더 무겁거나 추천을 적용했으면 추천 안 띄움', () {
    final ex = exerciseById('bb_bench')!;
    final done = SetEntry(targetReps: 10, targetWeight: 65, doneReps: 11, completed: true);
    expect(adviseNextSet(ex, done, SetEntry(targetReps: 10, targetWeight: 85), step: 2.5), isNull);
    final next = SetEntry(targetReps: 10, targetWeight: 65);
    final a = adviseNextSet(ex, done, next, step: 2.5)!;
    next.doneWeight = a.weight == next.targetWeight ? null : a.weight;
    next.doneReps = a.reps;
    expect(adviseNextSet(ex, done, next, step: 2.5), isNull);
  });
}
