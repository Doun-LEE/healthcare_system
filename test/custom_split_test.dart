import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/engine/splits.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('분할 직접 설정: 정한 날 부위대로 루틴이 짜이고 저장해도 유지', () async {
    final u = UserProfile(id: 'u', name: 'a', onboarded: true, splitDays: 2, splitCustom: true, customSplit: [
      [MuscleGroup.chest, MuscleGroup.back],
      [MuscleGroup.legs],
      [MuscleGroup.shoulder, MuscleGroup.arms],
    ]);
    expect(splitCycleOf(u).length, 3);
    expect(splitLabelOf(u), '직접 3분할');
    final back = UserProfile.fromJson(u.toJson());
    expect(back.splitCustom, isTrue);
    expect(back.customSplit, u.customSplit);

    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [u],
      gyms: [Gym(id: 'g', name: 'A', equipment: [for (final t in EquipmentType.values) GymEquipment(id: t.name, type: t)])],
    ));
    final s = AppState(store);
    await s.load();
    final plans = await s.generatePlans(from: s.today, to: s.today.add(const Duration(days: 13)), restDays: {});
    final work = plans.where((p) => !p.isRest).toList();
    expect(work, isNotEmpty);
    final allowed = [for (final d in u.customSplit) d.toSet()];
    for (final p in work) {
      final main = p.focus.where((g) => g != MuscleGroup.abs && g != MuscleGroup.cardio).toSet();
      expect(allowed.any((d) => d.containsAll(main)), isTrue, reason: '${p.focus}');
    }
  });
}
