import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:fit_routine/services/chat.dart';
import 'package:fit_routine/services/partner.dart';
import 'package:fit_routine/services/routine_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('친구 프로필 루틴 → 공유 코드: 세트 수와 가장 무거운 세트 횟수', () {
    final p = PartnerPlan(
      date: DateTime(2026, 12, 15),
      title: '가슴',
      focus: [MuscleGroup.chest],
      finished: true,
      exercises: const [
        PartnerExercise(exerciseId: 'bb_bench', equipment: 'barbell', sets: [
          PartnerSet(reps: 12, weight: 40, done: true),
          PartnerSet(reps: 8, weight: 60, done: true),
          PartnerSet(reps: 8, weight: 60, done: true),
        ]),
        PartnerExercise(exerciseId: 'no_such_exercise', sets: [PartnerSet(reps: 10, weight: 10, done: true)]),
      ],
    );
    final r = decodeRoutine(encodePartnerPlan(p, from: '친구'))!;
    expect(r.title, '가슴');
    expect(r.from, '친구');
    expect(r.items.length, 1);
    expect(r.items.single.exerciseId, 'bb_bench');
    expect(r.items.single.sets, 3);
    expect(r.items.single.reps, 8);
    expect(r.items.single.equipment, EquipmentType.barbell);
  });

  test('채팅 메시지에 루틴 코드가 실린다', () {
    final m = ChatMessage.fromJson('id', {'fromUid': 'a', 'text': '📋 루틴 공유', 'code': 'FR1:abc', 'at': 0});
    expect(m.code, 'FR1:abc');
    expect(ChatMessage.fromJson('id', {'fromUid': 'a', 'text': 'hi'}).code, isNull);
  });

  test('불러올 루틴에 내 헬스장에 없는 기구가 있으면 그 종류를 알려 준다', () async {
    final store = MemoryStore();
    await store.save(AppData(
      currentUserId: 'u',
      profiles: [UserProfile(id: 'u', name: '나', onboarded: true)],
      gyms: [Gym(id: 'g', name: '우리 헬스장', equipment: [GymEquipment(id: 'd', type: EquipmentType.dumbbell), GymEquipment(id: 'b', type: EquipmentType.flatBench)])],
    ));
    final s = AppState(store);
    await s.load();
    final code = encodeRoutine(DayPlan(
      id: 'p',
      userId: 'f',
      date: DateTime(2026, 12, 18),
      kind: DayKind.workout,
      focus: [MuscleGroup.back],
      exercises: [
        PlannedExercise(exerciseId: 'pullover_m', equipmentType: EquipmentType.pulloverMachine, restSeconds: 60, sets: [SetEntry(targetReps: 12, targetWeight: 40)]),
        PlannedExercise(exerciseId: 'db_pullover', equipmentType: EquipmentType.dumbbell, restSeconds: 60, sets: [SetEntry(targetReps: 12, targetWeight: 20)]),
      ],
    ));
    final (gym, types) = s.missingEquipmentFor(code, DateTime.now());
    expect(gym?.id, 'g');
    expect(types, [EquipmentType.pulloverMachine]);
    await s.addEquipment('g', EquipmentType.pulloverMachine, brand: 'x');
    expect(s.missingEquipmentFor(code, DateTime.now()).$2, isEmpty);
  });
}
