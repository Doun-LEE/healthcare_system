import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('당기기 날(등·팔·복근): 등이 메인, 팔·복근은 보조', () {
    for (var seed = 0; seed < 10; seed++) {
      final plan = SessionGenerator(SessionRequest(
        groups: [MuscleGroup.back, MuscleGroup.arms, MuscleGroup.abs],
        available: {...EquipmentType.values},
        progress: const {},
        profile: UserProfile(id: 'u', name: 'a', sessionMinutes: 100),
        minutesBudget: 100,
        seed: seed,
      )).generate().where((p) => !p.warmup).toList();
      int sets(MuscleGroup g) => plan.where((p) => p.effectiveGroup == g).fold(0, (a, p) => a + p.sets.length);
      int n(MuscleGroup g) => plan.where((p) => p.effectiveGroup == g).length;
      expect(n(MuscleGroup.back), greaterThan(n(MuscleGroup.arms)), reason: 'seed $seed');
      expect(sets(MuscleGroup.back), greaterThan(sets(MuscleGroup.arms) + 2), reason: 'seed $seed');
      for (final p in plan.where((p) => p.effectiveGroup == MuscleGroup.arms)) {
        expect(p.sets.length, lessThanOrEqualTo(3));
      }
    }
  });
}
