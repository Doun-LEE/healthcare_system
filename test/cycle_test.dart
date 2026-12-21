import 'package:fit_routine/data/catalog.dart';
import 'package:fit_routine/engine/planner.dart';
import 'package:fit_routine/engine/session_generator.dart';
import 'package:fit_routine/engine/splits.dart';
import 'package:fit_routine/engine/substitute.dart';
import 'package:fit_routine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

const _gym = {
  EquipmentType.bodyweight, EquipmentType.barbell, EquipmentType.dumbbell, EquipmentType.flatBench,
  EquipmentType.squatRack, EquipmentType.cableMachine, EquipmentType.latPulldown, EquipmentType.seatedRow,
  EquipmentType.legPress, EquipmentType.legExtension, EquipmentType.legCurl, EquipmentType.pecDeck,
  EquipmentType.shoulderPress,
};

var _n = 0;
String _id() => 'c${_n++}';

DayPlan _h(DateTime d, String title, List<MuscleGroup> focus) => DayPlan(
      id: _id(), userId: 'u', date: d, kind: DayKind.workout, focus: focus, title: title,
      exercises: const [], finishedAt: d,
    );

void main() {
  test('a cardio-only day does not reset a 4-day split back to chest', () {
    final u = UserProfile(id: 'u', name: 'x', splitDays: 4, includeCardio: false, warmupMode: 'off');
    final history = [
      _h(DateTime(2026, 10, 21), '하체', [MuscleGroup.legs]),
      _h(DateTime(2026, 10, 22), '가슴·삼두', [MuscleGroup.chest, MuscleGroup.arms]),
      _h(DateTime(2026, 10, 23), '등·이두', [MuscleGroup.back, MuscleGroup.arms]),
      _h(DateTime(2026, 10, 24), '어깨·복근', [MuscleGroup.shoulder, MuscleGroup.abs]),
      _h(DateTime(2026, 10, 25), '유산소', [MuscleGroup.cardio]),
    ];
    final plans = Planner(PlannerInput(
      profile: u, from: DateTime(2026, 10, 27), to: DateTime(2026, 10, 30), restDays: const {},
      available: _gym, progress: {}, history: history, newId: _id,
    )).build();
    final titles = plans.where((p) => !p.isRest).map((p) => p.title).toList();
    expect(titles.first, '하체');
    expect(titles.where((t) => t!.startsWith('가슴')).length, lessThanOrEqualTo(1));
  });

  test('순서상 다음 날이 회복됐으면 순서대로(오래 쉰 부위는 덧붙인다)', () {
    final u = UserProfile(id: 'u', name: 'x', splitDays: 4, includeCardio: false, warmupMode: 'off');
    final history = [
      _h(DateTime(2026, 10, 15), '하체', [MuscleGroup.legs]),
      _h(DateTime(2026, 10, 20), '어깨·복근', [MuscleGroup.shoulder, MuscleGroup.abs]),
      _h(DateTime(2026, 10, 24), '친구랑 등', [MuscleGroup.back, MuscleGroup.arms]),
      _h(DateTime(2026, 10, 25), '가슴·삼두', [MuscleGroup.chest, MuscleGroup.arms]),
    ];
    final plans = Planner(PlannerInput(
      profile: u, from: DateTime(2026, 10, 27), to: DateTime(2026, 10, 27), restDays: const {},
      available: _gym, progress: {}, history: history, newId: _id,
    )).build();
    // 순서상 다음은 등(회복됨) → 등 그대로. 열흘 넘게 쉰 하체는 덧붙는다.
    expect(plans.first.title, '등·이두 + 하체');
  });

  test('3분할: 가슴 다음은 등(하체가 하루 더 먼저 풀려도 앞당기지 않는다)', () {
    final u = UserProfile(id: 'u', name: 'x', splitDays: 3, includeCardio: false, warmupMode: 'off');
    final history = [
      _h(DateTime(2026, 12, 12), '하체', [MuscleGroup.legs, MuscleGroup.abs]),
      _h(DateTime(2026, 12, 16), '당기기 (등·이두)', [MuscleGroup.back, MuscleGroup.arms, MuscleGroup.abs]),
      _h(DateTime(2026, 12, 17), '밀기 (가슴·어깨·삼두)', [MuscleGroup.chest, MuscleGroup.shoulder, MuscleGroup.arms]),
    ];
    final plans = Planner(PlannerInput(
      profile: u, from: DateTime(2026, 12, 20), to: DateTime(2026, 12, 20), restDays: const {},
      available: _gym, progress: {}, history: history, newId: _id,
    )).build();
    expect(plans.first.title, startsWith('당기기'));
  });

    test('titles with an added part or a partner suffix still map to the split day', () {
    final cycle = splitCycles[4]!;
    expect(Planner.cycleIndexOf(_h(DateTime(2026), '등·이두 + 하체', [MuscleGroup.back, MuscleGroup.arms, MuscleGroup.legs]), cycle), 1);
    expect(Planner.cycleIndexOf(_h(DateTime(2026), '가슴·삼두 · 유주연와 함께', [MuscleGroup.chest, MuscleGroup.arms]), cycle), 0);
    expect(Planner.cycleIndexOf(_h(DateTime(2026), '유산소', [MuscleGroup.cardio]), cycle), isNull);
  });

  test('sports can always be added but are never picked automatically', () {
    expect(exerciseById('soccer')!.canDoWith({EquipmentType.barbell}), isTrue);
    expect(exerciseById('reverse_pec_deck')!.name, '리버스 펙덱 플라이');
    final out = SessionGenerator(SessionRequest(
      groups: [MuscleGroup.cardio], available: {..._gym, EquipmentType.outdoor}, progress: {},
      profile: UserProfile(id: 'u', name: 'x', includeCardio: true, warmupMode: 'off'), minutesBudget: 60,
    )).generate();
    expect(out.any((e) => exerciseById(e.exerciseId)!.activity), isFalse);
    expect(cardioLevels['versa']!.max, 50);
  });

  test('swap recommendations skip what is already in the day', () {
    PlannedExercise pe(String id) => PlannedExercise(
        exerciseId: id, equipmentType: exerciseById(id)!.pickEquipment(_gym), restSeconds: 60,
        sets: [SetEntry(targetReps: 10, targetWeight: 20)]);
    final day = [pe('bb_bench'), pe('pec_deck'), pe('cable_fly')];
    final picks = recommendSwaps(day, 2, _gym);
    expect(picks, isNotEmpty);
    expect(picks.map((p) => p.exercise.id), isNot(contains('pec_deck')));
    expect(picks.every((p) => p.exercise.group == MuscleGroup.chest), isTrue);
  });

  test('search ignores spacing and matches partial names', () {
    List<String> find(String q) => [for (final e in exerciseCatalog) if (exerciseMatches(e, q)) e.id];
    expect(find('불가리안 스쿼트'), contains('bulgarian'));
    expect(find('런지'), contains('lunge'));
    expect(find('덤벨 스티프'), contains('db_stiff_deadlift'));
    expect(find('바벨스티프'), contains('bb_stiff_deadlift'));
  });

  test('어깨 나눠 하기: 가슴 날(어깨 포함) 다음 날도 등 차례면 등', () {
    final u = UserProfile(id: 'u', name: 'x', splitDays: 3, includeCardio: false, warmupMode: 'off', shoulderSplit: true);
    final history = [
      _h(DateTime(2026, 12, 14), '당기기 (등·이두)', [MuscleGroup.back, MuscleGroup.arms, MuscleGroup.abs]),
      _h(DateTime(2026, 12, 16), '하체', [MuscleGroup.legs, MuscleGroup.abs]),
      _h(DateTime(2026, 12, 20), '밀기 (가슴·어깨·삼두)', [MuscleGroup.chest, MuscleGroup.shoulder, MuscleGroup.arms]),
    ];
    final plans = Planner(PlannerInput(
      profile: u, from: DateTime(2026, 12, 21), to: DateTime(2026, 12, 21), restDays: const {},
      available: _gym, progress: {}, history: history, newId: _id,
    )).build();
    expect(plans.first.title, startsWith('당기기'));
  });
}
