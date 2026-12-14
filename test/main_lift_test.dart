import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/engine/splits.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('등 날: 바벨 메인(데드·바벨 로우 등)이 들어가고 복근은 1개, 어깨 나눠 하기면 후면 어깨도', () {
    final u = UserProfile(id: 'u', name: 'u', level: TrainingLevel.intermediate, splitDays: 3, shoulderSplit: true, sessionMinutes: 130);
    final pull = splitCycleOf(u)[1].groups;
    for (var seed = 0; seed < 5; seed++) {
      final plan = SessionGenerator(SessionRequest(
        groups: pull,
        available: EquipmentType.values.toSet(),
        progress: {},
        profile: u,
        minutesBudget: 130,
        seed: seed,
      )).generate();
      final main = [for (final p in plan) if (!p.warmup) exerciseById(p.exerciseId)!];
      expect(main.any((e) => e.group == MuscleGroup.back && e.compound && e.loadType == LoadType.barbell), isTrue);
      expect(main.where((e) => e.group == MuscleGroup.abs).length, lessThanOrEqualTo(1));
      expect(main.any((e) => e.group == MuscleGroup.shoulder), isTrue);
      // 어깨를 붙여도 등 날 팔은 이두
      expect(main.where((e) => e.group == MuscleGroup.arms).every((e) => e.emphasis.any((x) => x.contains('이두') || x.contains('상완근'))), isTrue);
    }
  });
}
