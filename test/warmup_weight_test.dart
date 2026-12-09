import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppState> _app() async {
  final store = MemoryStore();
  final eq = [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)];
  await store.save(AppData(
    currentUserId: 'u',
    profiles: [UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 3)],
    gyms: [Gym(id: 'g1', name: 'A', equipment: eq)],
  ));
  final s = AppState(store);
  await s.load();
  return s;
}

void main() {
  test('워밍업에서 실제로 든 무게를 기억해 다음 워밍업에 쓴다', () async {
    final s = await _app();
    await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    if (!p.exercises.any((e) => e.warmup && e.sets.first.targetWeight > 0)) await s.addWarmup(p);
    final w = p.exercises.where((e) => e.warmup && e.sets.first.targetWeight > 0).firstOrNull;
    expect(w, isNotNull);
    final id = w!.exerciseId;
    // 처방보다 조금 무겁게(+5kg) 들고 체크
    final up = w.sets.first.targetWeight * 1.5;
    await s.updateSet(p, w, 0, weight: up, completed: true);
    expect(s.currentUser!.warmupWeights[id], up);
    // 같은 운동을 워밍업으로 새로 처방하면 +5kg
    final tomorrow = s.today.add(const Duration(days: 1));
    await s.changeDayFocus(tomorrow, [MuscleGroup.back], shiftFollowing: false);
    final p2 = s.planOn(tomorrow)!;
    for (final e in p2.exercises.where((e) => e.warmup && e.exerciseId == id)) {
      expect(e.sets.first.targetWeight, up);
    }
  });

  test('잘못 체크했다 풀면 시작도 취소되고 다시 체크로 안 돌아온다', () async {
    final s = await _app();
    await s.changeDayFocus(s.today, [MuscleGroup.chest], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    final e = p.exercises.firstWhere((e) => !e.warmup);
    await s.toggleSet(p, e, 0);
    expect(e.sets[0].completed, isTrue);
    expect(p.startedAt, isNotNull);
    await s.toggleSet(p, e, 0);
    expect(e.sets[0].completed, isFalse);
    expect(p.startedAt, isNull);
  });

  test('워밍업을 본 운동 무게로 했으면 본세트로 옮기고 워밍업 무게로 기억 안 함', () async {
    final s = await _app();
    await s.changeDayFocus(s.today, [MuscleGroup.back], shiftFollowing: false);
    final p = s.planOn(s.today)!;
    if (!p.exercises.any((e) => e.warmup && e.sets.first.targetWeight > 0)) await s.addWarmup(p);
    final w = p.exercises.firstWhere((e) => e.warmup && e.sets.first.targetWeight > 0);
    final id = w.exerciseId;
    final heavy = w.sets.first.targetWeight * 4;
    await s.updateSet(p, w, 0, weight: heavy, completed: true);
    final moved = p.exercises.where((e) => e.exerciseId == id).toList();
    expect(moved.length, 1);
    expect(moved.single.warmup, isFalse);
    expect(moved.single.sets.first.completed, isTrue);
    expect(s.currentUser!.warmupWeights[id], isNot(heavy));
    expect(p.exercises.indexOf(moved.single), greaterThan(p.exercises.lastIndexWhere((e) => e.warmup)));
  });
}
