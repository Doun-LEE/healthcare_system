import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 21);
  SessionGenerator gen({Map<String, String> pref = const {}, Map<String, DateTime>? used}) => SessionGenerator(SessionRequest(
        groups: const [MuscleGroup.back],
        available: const {EquipmentType.latPulldown},
        progress: {'lat_pulldown': ExerciseProgress(exerciseId: 'lat_pulldown', workingWeight: 60)..lastMachine = '뉴텍 랫풀다운'},
        profile: UserProfile(id: 'u', name: 't', machinePref: Map.of(pref)),
        minutesBudget: 60,
        now: now,
        machines: const {EquipmentType.latPulldown: ['뉴텍 랫풀다운', '엠토쳐 랫풀다운']},
        machineLastUsed: used ?? {'뉴텍 랫풀다운': now.subtract(const Duration(days: 3)), '엠토쳐 랫풀다운': now.subtract(const Duration(days: 20))},
      ));

  test('같은 종류 기구가 여러 대면 가장 오래 안 쓴 기구로', () {
    expect(gen().planExercise(exerciseById('lat_pulldown')!).machine, '엠토쳐 랫풀다운');
  });

  test('한 번도 안 쓴 기구가 먼저', () {
    final pe = gen(used: {'뉴텍 랫풀다운': now.subtract(const Duration(days: 30))}).planExercise(exerciseById('lat_pulldown')!);
    expect(pe.machine, '엠토쳐 랫풀다운');
  });

  test('직접 고른 기구가 있으면 그 기구', () {
    final pe = gen(pref: {'lat_pulldown': '뉴텍 랫풀다운'}).planExercise(exerciseById('lat_pulldown')!);
    expect(pe.machine, '뉴텍 랫풀다운');
  });

  test('카프 레이즈: 전용 기구가 없으면 레그 프레스보다 V 스쿼트에서', () {
    final ex = exerciseById('calf_raise')!;
    expect(ex.pickEquipment({EquipmentType.legPress, EquipmentType.vSquat}), EquipmentType.vSquat);
    expect(ex.pickEquipment({EquipmentType.legPress, EquipmentType.vSquat, EquipmentType.calfRaise}), EquipmentType.calfRaise);
  });
}
