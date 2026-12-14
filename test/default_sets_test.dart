import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('기본 세트 수를 정하면 그대로, 시간이 길면 세트 대신 운동이 늘어난다', () {
    final u = UserProfile(id: 'u', name: 'u', includeCardio: false, mainSets: 3, warmupSets: 3, sessionMinutes: 130);
    final plan = SessionGenerator(SessionRequest(
      groups: [MuscleGroup.legs],
      available: EquipmentType.values.toSet(),
      progress: {},
      profile: u,
      minutesBudget: 130,
      seed: 1,
    )).generate();
    final main = plan.where((p) => !p.warmup && exerciseById(p.exerciseId)!.loadType != LoadType.cardio).toList();
    expect(main.every((p) => p.sets.length <= 3), isTrue, reason: '${main.map((p) => p.sets.length)}');
    expect(main.length, greaterThan(4));
    final warm = plan.where((p) => p.warmup && exerciseById(p.exerciseId)!.loadType != LoadType.cardio && p.sets.length > 1);
    expect(warm.every((p) => p.sets.length == 3), isTrue);
    final grown = SessionGenerator.fitSets(main, 300, shrink: false, maxSets: 3);
    expect(grown.every((p) => p.sets.length <= 3), isTrue);
    expect(UserProfile.fromJson(u.toJson()).mainSets, 3);
  });
}
