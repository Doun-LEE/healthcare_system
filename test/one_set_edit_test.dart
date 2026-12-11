import 'package:fit_routine/core/store.dart';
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

void main() {
  test('처방 바꾸기: 기본은 다른 세트도 같은 만큼, 이 세트만이면 그 세트만', () async {
    final s = await _state();
    final p = s.planOn(s.today)!;
    final pe = p.exercises.firstWhere((e) => !e.warmup && e.sets.length > 2);
    final reps = [for (final x in pe.sets) x.targetReps];

    await s.setTarget(p, pe, index: 1, reps: reps[1] + 2, onlyThis: true);
    expect([for (final x in pe.sets) x.targetReps], [for (var i = 0; i < reps.length; i++) i == 1 ? reps[i] + 2 : reps[i]]);

    await s.setTarget(p, pe, index: 0, reps: reps[0] + 1);
    expect(pe.sets[0].targetReps, reps[0] + 1);
    expect(pe.sets[1].targetReps, reps[1] + 3);
    expect(pe.sets[2].targetReps, reps[2] + 1);
  });

  test('이 세트만 선택은 프로필에 저장된다', () {
    final u = UserProfile(id: 'u', name: 'a', oneSetEdit: true);
    expect(UserProfile.fromJson(u.toJson()).oneSetEdit, isTrue);
    expect(UserProfile.fromJson(UserProfile(id: 'u', name: 'a').toJson()).oneSetEdit, isFalse);
  });
}
