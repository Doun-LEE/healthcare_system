import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('고정 세트: 운동일마다 넣고, 같은 부위 자동 운동은 대신, 그 날 뺀 건 다시 안 넣음, 끄면 빠짐', () async {
    final store = MemoryStore();
    final eq = [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)];
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
      gyms: [Gym(id: 'g1', name: 'A', equipment: eq)],
    ));
    final s = AppState(store);
    await s.load();
    await s.generatePlans(from: s.today, to: s.today.add(const Duration(days: 6)), restDays: {});
    final abs = exerciseCatalog.where((e) => e.group == MuscleGroup.abs && e.loadType != LoadType.cardio && !e.warmupOnly && !e.activity).take(2).map((e) => e.id).toList();
    final f = FixedSet(id: 'f1', name: '내 복근', exerciseIds: abs);
    await s.saveFixedSet(f);

    final work = [for (var i = 0; i < 7; i++) s.planOn(s.today.add(Duration(days: i)))].whereType<DayPlan>().where((p) => !p.isRest).toList();
    expect(work, isNotEmpty);
    for (final p in work) {
      final mine = p.exercises.where((e) => e.fromSet == 'f1').map((e) => e.exerciseId).toSet();
      expect(mine, abs.toSet(), reason: dateKey(p.date));
      // 다른 복근 자동 운동은 없음(세트로 대신)
      final otherAbs = p.exercises.where((e) => !e.warmup && e.fromSet == null && exerciseById(e.exerciseId)!.group == MuscleGroup.abs && exerciseById(e.exerciseId)!.loadType != LoadType.cardio);
      expect(otherAbs, isEmpty, reason: dateKey(p.date));
    }
    // 그 날 하나 빼면 다시 안 넣음
    final p0 = work.first;
    final one = p0.exercises.firstWhere((e) => e.fromSet == 'f1');
    await s.removeExercise(p0, one);
    expect(p0.exercises.where((e) => e.fromSet == 'f1').length, abs.length - 1);
    // 저장·복원
    final back = UserProfile.fromJson(s.currentUser!.toJson());
    expect(back.fixedSets.single.exerciseIds, abs);
    expect(DayPlan.fromJson(p0.toJson()).setsApplied['f1'], isNotNull);
    // 끄면 빠짐
    f.on = false;
    await s.saveFixedSet(f);
    for (final p in work) {
      expect(p.exercises.where((e) => e.fromSet == 'f1'), isEmpty);
    }
  });
}
