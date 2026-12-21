import 'package:flutter_test/flutter_test.dart';

import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/models/models.dart';

void main() {
  test('워밍업: 본 운동과 같은 계열은 빠지고, 활성화 개수는 운동 시간에 비례(95분 → 2개)', () {
    final profile = UserProfile(
      id: 'u',
      name: 't',
      level: TrainingLevel.intermediate,
      warmupMode: 'custom',
      sessionMinutes: 95,
      warmupByGroupIds: {
        'back': ['db_pullover', 'pullup', 'straight_arm_pulldown', 'pullover_machine'],
        'legs': ['hip_abduction', 'hip_adduction'],
        'chest': ['pec_deck', 'db_pullover'],
      },
    );
    final out = SessionGenerator(SessionRequest(
      groups: [MuscleGroup.back, MuscleGroup.legs, MuscleGroup.chest, MuscleGroup.shoulder],
      available: {EquipmentType.barbell, EquipmentType.dumbbell, EquipmentType.pullUpBar, EquipmentType.assistedPullUp, EquipmentType.cableMachine, EquipmentType.hipAbductor, EquipmentType.hipAdductor, EquipmentType.pecDeck, EquipmentType.flatBench, EquipmentType.pulloverMachine},
      progress: const {},
      profile: profile,
      minutesBudget: 95,
      seed: 3,
    )).generate();
    final warm = out.where((e) => e.warmup).map((e) => e.exerciseId).toList();
    final mainIds = out.where((e) => !e.warmup).map((e) => e.exerciseId).toSet();
    expect(warm.length, lessThanOrEqualTo(2), reason: '95분이면 활성화 워밍업 2개까지: $warm');
    for (final w in warm) {
      final name = exerciseById(w)!.name;
      for (final m in mainIds) {
        final mn = exerciseById(m)!.name;
        expect(m.contains(w) || w.contains(m) || mn.contains(name) || name.contains(mn), isFalse, reason: '$w 는 본 운동 $m 와 같은 계열');
      }
    }
  });

  test('등 하나만 하는 날: 시간이 길어도 활성화 워밍업은 1개(본 운동 힘을 빼지 않게)', () {
    final profile = UserProfile(
      id: 'u',
      name: 't',
      level: TrainingLevel.intermediate,
      warmupMode: 'custom',
      sessionMinutes: 150,
      warmupByGroupIds: {
        'back': ['straight_arm_pd', 'db_pullover', 'assisted_pullup', 'cat_cow'],
      },
    );
    final out = SessionGenerator(SessionRequest(
      groups: [MuscleGroup.back],
      available: {EquipmentType.barbell, EquipmentType.dumbbell, EquipmentType.pullUpBar, EquipmentType.assistedPullUp, EquipmentType.cableMachine, EquipmentType.flatBench, EquipmentType.latPulldown},
      progress: const {},
      profile: profile,
      minutesBudget: 150,
      seed: 3,
    )).generate();
    final warm = out.where((e) => e.warmup && !stretchIds.contains(e.exerciseId)).map((e) => e.exerciseId).toList();
    expect(warm.length, lessThanOrEqualTo(1), reason: '$warm');
  });

  test('가슴 날의 덤벨 풀오버는 가슴으로 잡힌다(직접 고른 타깃은 그대로)', () {
    PlannedExercise po() => PlannedExercise(exerciseId: 'db_pullover', equipmentType: EquipmentType.dumbbell, restSeconds: 30, sets: [SetEntry(targetReps: 15, targetWeight: 20)]);
    final a = po();
    SessionGenerator.assignAltGroups([a], [MuscleGroup.chest, MuscleGroup.shoulder]);
    expect(a.effectiveGroup, MuscleGroup.chest);
    final b = po();
    SessionGenerator.assignAltGroups([b], [MuscleGroup.back, MuscleGroup.chest]);
    expect(b.effectiveGroup, MuscleGroup.back);
    final c = po()..groupOverride = MuscleGroup.back;
    SessionGenerator.assignAltGroups([c], [MuscleGroup.chest]);
    expect(c.effectiveGroup, MuscleGroup.back);
  });

  test('등·어깨·팔 날(130분+): 등 워밍업만 골라 뒀으면 워밍업은 등 1개(빈 부위 자리를 등으로 채우지 않는다)', () {
    final profile = UserProfile(
      id: 'u',
      name: 't',
      level: TrainingLevel.intermediate,
      warmupMode: 'custom',
      sessionMinutes: 150,
      warmupByGroupIds: {
        'back': ['db_pullover', 'pullup', 'straight_arm_pulldown'],
      },
    );
    for (var seed = 0; seed < 10; seed++) {
      final out = SessionGenerator(SessionRequest(
        groups: [MuscleGroup.back, MuscleGroup.shoulder, MuscleGroup.arms],
        available: {EquipmentType.barbell, EquipmentType.dumbbell, EquipmentType.pullUpBar, EquipmentType.cableMachine, EquipmentType.flatBench, EquipmentType.latPulldown},
        progress: const {},
        profile: profile,
        minutesBudget: 150,
        seed: seed,
      )).generate();
      final warm = out.where((e) => e.warmup && !stretchIds.contains(e.exerciseId)).map((e) => e.exerciseId).toList();
      expect(warm.length, lessThanOrEqualTo(1), reason: 'seed $seed: $warm');
    }
  });
}
