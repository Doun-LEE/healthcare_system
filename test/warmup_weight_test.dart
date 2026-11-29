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
    // 처방보다 무겁게(40kg) 들고 체크
    await s.updateSet(p, w, 0, weight: 40, completed: true);
    expect(s.currentUser!.warmupWeights[id], 40);
    // 같은 운동을 워밍업으로 새로 처방하면 40kg
    final tomorrow = s.today.add(const Duration(days: 1));
    await s.changeDayFocus(tomorrow, [MuscleGroup.back], shiftFollowing: false);
    final p2 = s.planOn(tomorrow)!;
    for (final e in p2.exercises.where((e) => e.warmup && e.exerciseId == id)) {
      expect(e.sets.first.targetWeight, 40);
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
}
