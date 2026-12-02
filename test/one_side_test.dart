import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('한쪽씩 한 운동은 다음 처방도 한쪽씩', () async {
    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
      gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
    ));
    final s = AppState(store);
    await s.load();
    final ex = exerciseCatalog.firstWhere((e) => e.group == MuscleGroup.back && canDoOneSide(e) && e.loadType == LoadType.machine);
    await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    final pe = (await s.addExercise(p, ex))!;
    // 다음 날 같은 운동을 미리 넣어 둔다(아직 양쪽)
    final tm = s.today.add(const Duration(days: 1));
    await s.changeDayFocus(tm, [MuscleGroup.back], shiftFollowing: false);
    final p2 = s.planOn(tm)!;
    final pe2 = (await s.addExercise(p2, ex))!;
    expect(pe2.oneSide, isFalse);

    await s.toggleOneSide(p, pe);
    await s.toggleSet(p, pe, 0);
    await s.finishDay(p);
    expect(s.progress[ex.id]!.lastOneSide, isTrue);
    expect(p2.exercises.lastWhere((e) => e.exerciseId == ex.id).oneSide, isTrue, reason: '아직 시작 안 한 다음 날도 한쪽씩으로');
    final again = (await s.addExercise(p2, ex))!;
    expect(again.oneSide, isTrue);
    expect(ExerciseProgress.fromJson(s.progress[ex.id]!.toJson()).lastOneSide, isTrue);
  });
}
