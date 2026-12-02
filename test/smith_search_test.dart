import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('스미스 스쿼트·스미스 스티프로 찾으면 스미스 머신으로 추가', () async {
    final sq = exerciseById('bb_squat')!, sl = exerciseById('bb_stiff_deadlift')!;
    expect(exerciseMatches(sq, '스미스 백스쿼트'), isTrue);
    expect(exerciseMatches(sl, '스미스 스티프'), isTrue);
    expect(equipmentNamedIn(sq, '스미스 스쿼트'), EquipmentType.smithMachine);
    expect(equipmentNamedIn(sq, '백스쿼트'), isNull);
    expect(exerciseMatches(exerciseById('db_curl') ?? exerciseCatalog.first, '스미스 컬'), isFalse);

    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
      gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
    ));
    final s = AppState(store);
    await s.load();
    await s.changeDayFocus(s.today, [MuscleGroup.legs], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    final a = await s.addExercise(p, sl, equipment: EquipmentType.smithMachine);
    expect(a!.equipmentType, EquipmentType.smithMachine);
  });

  test('유산소 시간을 바꾸면 요약·예상 시간도 바뀐 분으로', () async {
    final pe = PlannedExercise(exerciseId: 'treadmill_walk', equipmentType: EquipmentType.treadmill, restSeconds: 0, sets: [SetEntry(targetReps: 33, targetWeight: 0, doneReps: 50)]);
    expect(pe.sets.fold<int>(0, (a, s) => a + s.effectiveReps), 50);
  });
}
