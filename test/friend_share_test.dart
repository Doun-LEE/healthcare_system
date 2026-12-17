import 'package:fit_routine/models/models.dart';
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
}
