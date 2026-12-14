import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppState> _state() async {
  final store = MemoryStore();
  await store.save(AppData(
    currentUserId: 'u',
    profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
    gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
  ));
  final s = AppState(store);
  await s.load();
  await s.changeDayFocus(s.today, [MuscleGroup.chest, MuscleGroup.arms], shiftFollowing: false);
  return s;
}

List<String> _ids(DayPlan p) => [for (final e in p.exercises) if (!e.warmup) e.exerciseId];

void main() {
  test('정한 시간을 기억하고, 시간이 남으면 세트를 늘려 채운다', () async {
    final s = await _state();
    s.planOn(s.today)!.custom = false;
    final p = await s.applyCondition(s.today, condition: 8, loadFactor: 1.0, minutes: 120);
    expect(p!.custom, isFalse);
    expect(p.budgetMinutes, 120);
    expect(p.estimatedMinutes, greaterThan(100));
    expect(p.estimatedMinutes, lessThanOrEqualTo(120));
  });

  test('직접 바꾼 루틴은 컨디션 적용해도 운동 그대로, 시간은 세트로 맞춘다', () async {
    final s = await _state();
    var p = s.planOn(s.today)!;
    final drop = p.exercises.lastWhere((e) => !e.warmup);
    await s.removeExercise(p, drop);
    p = s.planOn(s.today)!;
    expect(p.custom, isTrue);
    final ids = _ids(p);
    final w = p.exercises.firstWhere((e) => !e.warmup && e.sets.any((x) => x.targetWeight > 0)).sets.last.targetWeight;

    p = (await s.applyCondition(s.today, condition: 9, loadFactor: 1.0, minutes: 150))!;
    // 내가 고른 운동은 순서 그대로 남고, 시간이 남으면 세트 대신 운동이 더해진다.
    expect(_ids(p).where(ids.contains).toList(), ids);
    expect(p.exercises.where((e) => !e.warmup).every((e) => e.sets.length <= 4 || ids.contains(e.exerciseId)), isTrue);
    expect(p.custom, isTrue);
    final longSets = p.exercises.fold<int>(0, (a, e) => a + e.sets.length);

    p = (await s.applyCondition(s.today, condition: 4, loadFactor: 0.8, minutes: 60))!;
    expect(_ids(p).where(ids.contains).length, lessThanOrEqualTo(ids.length));
    expect(p.exercises.fold<int>(0, (a, e) => a + e.sets.length), lessThan(longSets));
    expect(p.estimatedMinutes, lessThanOrEqualTo(60));
    final w2 = p.exercises.firstWhere((e) => !e.warmup && e.sets.any((x) => x.targetWeight > 0)).sets.last.targetWeight;
    expect(w2, lessThan(w));

    p = (await s.applyCondition(s.today, condition: 8, loadFactor: 1.0, minutes: 60))!;
    final w3 = p.exercises.firstWhere((e) => !e.warmup && e.sets.any((x) => x.targetWeight > 0)).sets.last.targetWeight;
    expect((w3 - w).abs(), lessThanOrEqualTo(5));
  });

  test('fitSets: 줄일 땐 운동당 2세트까지 먼저 줄인다', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    final out = SessionGenerator.fitSets(p.exercises, 40, canDrop: false);
    for (final e in out) {
      if (!e.warmup && e.sets.length > 2) {
        expect(SessionGenerator.estimateMinutes(out), lessThanOrEqualTo(40));
      }
    }
    expect(out.length, p.exercises.length);
  });

  test('디로드 중에도 컨디션 카드로 정한 시간은 그대로(무게만 가볍게)', () async {
    final s = await _state();
    s.planOn(s.today)!.custom = false;
    await s.startDeload();
    final p = (await s.applyCondition(s.today, condition: 8, loadFactor: 1.0, minutes: 120))!;
    expect(s.planOn(s.today)!.estimatedMinutes, greaterThan(100));
    expect(p.alcLoad, lessThan(1.0));
  });
}
