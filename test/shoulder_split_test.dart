import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/engine/splits.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _shoulderEmphasis(List<MuscleGroup> groups, UserProfile u, int seed) {
  final plan = SessionGenerator(SessionRequest(
    groups: groups,
    available: EquipmentType.values.toSet(),
    progress: {},
    profile: u,
    minutesBudget: 100,
    seed: seed,
  )).generate();
  return [
    for (final p in plan)
      if (!p.warmup && exerciseById(p.exerciseId)!.group == MuscleGroup.shoulder) exerciseById(p.exerciseId)!.emphasis.join(','),
  ];
}

void main() {
  test('어깨 나눠 하기: 등 날에 어깨가 붙고, 가슴 날은 전면·측면, 등 날은 후면 어깨', () {
    final u = UserProfile(id: 'u', name: 'u', includeCardio: false, warmupMode: 'off', splitDays: 3, shoulderSplit: true);
    final pull = splitCycleOf(u)[1];
    expect(pull.groups, contains(MuscleGroup.shoulder));
    expect(pull.title, splitCycles[3]![1].title);
    for (var seed = 0; seed < 4; seed++) {
      final push = _shoulderEmphasis(splitCycles[3]![0].groups, u, seed);
      expect(push, isNotEmpty);
      expect(push.every((e) => !e.startsWith('후면') && (e.contains('전면') || e.contains('측면'))), isTrue, reason: '$push');
      final back = _shoulderEmphasis(pull.groups, u, seed);
      expect(back, isNotEmpty);
      expect(back.every((e) => e.contains('후면')), isTrue, reason: '$back');
    }
    u.shoulderSplit = false;
    expect(splitCycleOf(u)[1].groups, isNot(contains(MuscleGroup.shoulder)));
  });
}
