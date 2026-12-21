/// 하루 세션 생성기 (요구사항 7, 8, 9, 12).
///
/// 입력: 오늘 다룰 부위들, 헬스장 보유 기구, 운동별 진행 상태(이력), 시간 예산.
/// 출력: 시간 예산 안에 들어가는 [PlannedExercise] 목록.
///
/// 선택 로직:
/// 1. 부위별 예산 배분 — 부위 수가 많으면(무분할) 부위당 1~2개, 적으면 3~5개.
/// 2. 각 부위 안에서 점수 = 우선도 + 복합운동 보너스
///    + "오래 안 한 운동" 보너스(요구사항 8)
///    + "이번 세션에 아직 안 들어온 세부 타깃" 보너스(요구사항 9: 등 하부/윗가슴 등 분산)
///    - 같은 기구 연속 사용 페널티.
/// 3. 운동마다 세트·횟수·무게·휴식을 정하고 예상 시간을 누적. 예산 초과 시 중단.
library;

import 'dart:math';

import '../data/body_model.dart';
import '../data/catalog.dart';
import '../models/models.dart';
import 'gear.dart';
import 'load_estimator.dart';
import 'splits.dart';

class SessionRequest {
  SessionRequest({
    required this.groups,
    required this.available,
    required this.progress,
    required this.profile,
    required this.minutesBudget,
    this.intensityFactor = 1.0,
    this.loadFactor = 1.0,
    this.now,
    this.equipmentMax = const {},
    this.equipmentStep = const {},
    this.seed,
    this.extraInjuries = const {},
    this.cardioOverride,
    this.avoidIds = const {},
    this.lastDayIds = const {},
    this.pinned = const [],
    this.recovery = const {},
    this.boost = const {},
    this.yesterdayGroups = const {},
    this.machines = const {},
    this.machineLastUsed = const {},
    this.lastDone = const {},
    this.prefOverride,
    this.tooHeavyIds = const {},
  });

  /// 넣지 않을 운동(파트너 운동: 함께 하는 누군가에게 빈 바조차 무거운 바벨 운동).
  final Set<String> tooHeavyIds;

  /// 기구 종류 → 그 헬스장에 있는 실제 기구 이름들(같은 종류가 여러 대면 2개 이상).
  /// 운동마다 지난번에 쓴 기구를 고르고, 그 기구에서의 무게를 쓴다.
  final Map<EquipmentType, List<String>> machines;

  /// 기구 이름 → 마지막으로 쓴 날(어느 운동이든). 같은 종류가 여러 대면 가장 오래 안 쓴 기구로 돌아가며 넣는다.
  final Map<String, DateTime> machineLastUsed;

  /// 운동 id → 마지막으로 한 날(파트너 운동: 함께 하는 사람들 기록 포함). '오래 안 한 운동' 점수에 쓴다.
  final Map<String, DateTime> lastDone;

  /// 운동 선호도(파트너 운동: 모두의 평균). null이면 프로필 선호도.
  final Map<String, double>? prefOverride;

  /// 전날 한 부위(워밍업 부위를 고를 때 전날 안 한 부위를 우선).
  final Set<MuscleGroup> yesterdayGroups;

  /// 데이터 기반 첨삭: 근육별 회복 정도(0 = 방금 자극, 1 = 완전 회복). 비어 있으면 반영 안 함.
  final Map<Muscle, double> recovery;

  /// 최근 몇 주 자극이 부족한 근육. 이 근육을 주동근으로 쓰는 운동에 보너스.
  final Set<Muscle> boost;

  /// 전날·전전날 한 운동(같은 자세·무게가 연일 겹치지 않게 피한다).
  final Set<String> avoidIds;

  /// 바로 직전 운동일에 한 운동(같은 운동·같은 계열이 연달아 오지 않게 더 강하게 피한다).
  final Set<String> lastDayIds;

  /// 사용자가 고정한 운동(다시 짜도 그대로 남긴다).
  final List<PlannedExercise> pinned;

  /// 파트너 운동 시 파트너의 부상 부위(양쪽 모두 제외).
  final Set<InjuryArea> extraInjuries;

  /// 유산소 포함 여부를 프로필 대신 강제할 때(파트너 운동: 둘 다 원할 때만).
  final bool? cardioOverride;

  bool get includeCardio => cardioOverride ?? profile.includeCardio;
  Set<InjuryArea> get injuries => {...profile.injuries, ...extraInjuries};

  /// 주의 부위(부상으로 뺀 부위는 제외): 운동은 넣되 가볍게.
  Set<InjuryArea> get cautions => profile.cautions.difference(injuries);

  final List<MuscleGroup> groups;
  final Set<EquipmentType> available;

  /// exerciseId → 진행 상태. 없는 운동은 처음 하는 것으로 본다.
  final Map<String, ExerciseProgress> progress;
  final UserProfile profile;
  final int minutesBudget;

  /// 연속 운동일 피로 등으로 볼륨(세트 수)을 줄일 때 <1.0.
  final double intensityFactor;

  /// 오늘 컨디션에 따른 무게 배율(0.5~1.1). 1.0이면 평소 작업 중량.
  final double loadFactor;
  final DateTime? now;

  /// 기구 종류별 최대 중량(사용자가 입력한 경우).
  final Map<EquipmentType, double> equipmentMax;

  /// 기구 종류별 무게 한 칸(kg). 핀 머신 5, 원판 2.5 등. 없으면 운동의 기본 단위.
  final Map<EquipmentType, double> equipmentStep;
  final int? seed;

  /// 이 운동/기구에 맞는 무게 단위.
  double stepFor(Exercise ex, EquipmentType eq) {
    final s = equipmentStep[eq];
    if (s != null && s > 0) return s;
    return ex.loadType.increment;
  }
}

class SessionGenerator {
  SessionGenerator(this.req)
      : _rng = Random(req.seed),
        _estimator = LoadEstimator(req.profile);

  final SessionRequest req;
  final Random _rng;
  final LoadEstimator _estimator;

  /// 세트 1회 수행 시간(초) 추정. 횟수×4초 + 준비 20초.
  static int _workSeconds(int reps, bool unilateral) =>
      (reps * 4 + 20) * (unilateral ? 2 : 1);

  /// 운동 간 전환/세팅 시간(초). 기구 이동·무게 세팅·대기 포함.
  static const int _transitionSec = 120;

  /// 한 세션의 근력 운동 개수 상한. 부위 수에 비례하되 9개를 넘기지 않는다.
  static int _maxExercises(int groupCount) => min(9, 2 + groupCount * 2);

  /// 워밍업·마무리 스트레칭에 고정으로 빼두는 시간(분).
  static const int _overheadMin = 8;

  Set<String> _reserved = const {};

  List<PlannedExercise> generate() {
    final groups = req.groups
        .where((g) => g != MuscleGroup.cardio || req.includeCardio)
        .toList();
    if (groups.isEmpty) return [];

    final budgetSec = max(20, req.minutesBudget - _overheadMin) * 60;
    final fatLoss = req.profile.goal == TrainingGoal.fatLoss;
    final cardioSec = (groups.contains(MuscleGroup.cardio) ||
            req.includeCardio && (fatLoss || _shouldAppendCardio(groups)))
        ? (fatLoss ? min(30 * 60, budgetSec ~/ 4) : min(20 * 60, budgetSec ~/ 6))
        : 0;
    final strengthBudget = budgetSec - cardioSec;

    final strengthGroups =
        groups.where((g) => g != MuscleGroup.cardio).toList();
    // 직접 정한 워밍업 운동은 본 운동으로 뽑지 않는다(워밍업 자리에 넣는다).
    final pf = req.profile;
    _reserved = pf.warmupMode == 'custom'
        ? {...pf.warmupIds, for (final g in strengthGroups) ...?pf.warmupByGroupIds[g.name]}
        : <String>{};
    final perGroup = _exercisesPerGroup(strengthGroups.length);

    // 고정한 운동은 먼저 넣는다(시간·개수에 포함).
    final picked = <PlannedExercise>[
      for (final p in req.pinned)
        if (exerciseById(p.exerciseId) != null && !p.warmup) p,
    ];
    final usedEmphasis = <String>{for (final p in picked) ...exerciseById(p.exerciseId)!.emphasis};
    var usedSec = picked.fold<int>(0, (a, p) => a + _costSec(p, exerciseById(p.exerciseId)!));
    EquipmentType? lastEquipment;

    // 시간이 길면 세트를 늘리기보다 운동을 더 넣는다(15분에 하나꼴, 최대 9개).
    final maxExercises = max(min(9, max(_maxExercises(strengthGroups.length), req.minutesBudget ~/ 15)), picked.length);
    // 등·가슴·하체·어깨가 메인인 날은 팔·복근을 보조로: 메인 부위에 운동을 더 주고, 남는 시간도 메인부터 채운다.
    const small = {MuscleGroup.arms, MuscleGroup.abs};
    final hasMain = strengthGroups.any((g) => !small.contains(g)) && strengthGroups.any(small.contains);
    // 복근은 보조라 1개만(메인 부위에 운동을 더 준다).
    int quota(MuscleGroup g) => !hasMain ? perGroup : g == MuscleGroup.abs ? 1 : small.contains(g) ? max(1, perGroup - 1) : perGroup + 1;
    final order = hasMain
        ? [...strengthGroups.where((g) => !small.contains(g)), ...strengthGroups.where(small.contains)]
        : strengthGroups;
    int countOf(MuscleGroup g) => picked.where((p) => p.effectiveGroup == g).length;

    // 0차: 시간이 모자라도 그 날 부위는 하나씩은 꼭 넣는다(세트를 2개까지 줄여서라도).
    // 1차: 부위별 할당 수까지. 2차: 남는 시간이 있으면 보조 운동으로 채운다.
    // 3차 이후: 그래도 시간이 남으면 부위마다 하나씩 더(세트를 늘리지 않고 운동 추가).
    for (var round = 0; round < 6; round++) {
      for (final g in round == 0 ? strengthGroups : order) {
        final already = countOf(g);
        final want = switch (round) {
          0 => already == 0 ? 1 : 0,
          1 => quota(g) - already,
          _ => (hasMain && small.contains(g) && round < 4) || already >= quota(g) + round - 1 ? 0 : 1,
        };
        var added = 0;
        while (added < want && picked.length < maxExercises) {
          final candidate = _best(g, picked, usedEmphasis, lastEquipment, strengthGroups);
          if (candidate == null) break;
          // 시간 채우기용 추가 운동은 직전 운동일에 한 운동(같은 계열 포함)이면 넣지 않는다.
          if ((round >= 2 || picked.length >= _maxExercises(strengthGroups.length)) && (req.avoidIds.contains(candidate.id) || req.avoidIds.any((id) => familyOf(id) == familyOf(candidate.id)))) break;
          var planned = _plan(candidate);
          // 보조 부위 운동은 3세트까지(메인 부위 세트를 뺏지 않게).
          if (hasMain && small.contains(g) && planned.sets.length > 3) planned = planned.copyWith(sets: planned.sets.take(3).toList());
          final cost = _costSec(planned, candidate);
          if (usedSec + cost > strengthBudget) {
            // 시간이 없으면 세트 수를 줄여서라도 한 번 시도. 첫 운동은 최소 2세트로라도 넣는다.
            final trimmed = _trim(planned, strengthBudget - usedSec, candidate) ?? (round == 0 ? _minSets(planned) : null);
            if (trimmed == null) break;
            picked.add(trimmed);
            usedSec += _costSec(trimmed, candidate);
            usedEmphasis.addAll(candidate.emphasis);
            lastEquipment = trimmed.equipmentType;
            added++;
            break;
          }
          picked.add(planned);
          usedSec += cost;
          usedEmphasis.addAll(candidate.emphasis);
          lastEquipment = planned.equipmentType;
          added++;
        }
      }
      if (round > 0 && (usedSec > strengthBudget * 0.85 || picked.length >= maxExercises)) break;
    }

    if (cardioSec > 0) {
      final cardio = _best(MuscleGroup.cardio, picked, usedEmphasis, null, strengthGroups);
      final cardioFirst = req.profile.sectionOrder.isNotEmpty && req.profile.sectionOrder.first == 'cardio';
      if (cardio != null) {
        final minutes = (cardioSec / 60).round().clamp(10, 30);
        final level = cardioLevelFor(cardio, req.profile, req.progress[cardio.id]);
        final spec = cardioLevels[cardio.id];
        final speed = cardioSpeedFor(cardio, req.profile, req.progress[cardio.id]);
        picked.add(PlannedExercise(
          exerciseId: cardio.id,
          equipmentType: cardio.pickEquipment(req.available),
          restSeconds: 0,
          sets: [SetEntry(targetReps: minutes, targetWeight: 0, level: level, speed: speed)],
          note: '${cardioFirst ? '워밍업' : '마무리'} 유산소 $minutes분${level != null && spec != null ? ' · ${spec.format(level, s: speed)}' : ''}',
        ));
      }
    }
    // 스트레칭은 맨 처음, 워밍업은 웨이트 구역 바로 앞(구역 순서에 따라 유산소·복근 뒤일 수 있다).
    final out = sortSections([..._warmups(strengthGroups, picked), ...orderForSession(picked, req.profile)], req.profile.sectionOrder);
    assignAltGroups(out, groups);
    return out;
  }

  /// 두 부위로 쓰는 운동(덤벨 풀오버: 등·가슴)은 그 날 부위 쪽으로 잡는다.
  /// 가슴 날의 풀오버가 '등'으로 표시·기록되지 않게. 사용자가 직접 바꾼 타깃은 그대로.
  static void assignAltGroups(List<PlannedExercise> list, Iterable<MuscleGroup> focus) {
    final f = focus.toSet();
    for (final pe in list) {
      if (pe.groupOverride != null) continue;
      final ex = exerciseById(pe.exerciseId);
      if (ex == null || f.contains(ex.group)) continue;
      final alt = ex.altGroups.where(f.contains).firstOrNull;
      if (alt != null) pe.groupOverride = alt;
    }
  }

  /// 본 운동 전 워밍업: 동적 스트레칭 + 그 날 주요 부위 활성화 운동(가볍게 2세트).
  /// 직접 고른 목록이 있으면 그것, 끄면 없음. 본 루틴과 겹치는 운동은 뺀다.
  List<PlannedExercise> _warmups(List<MuscleGroup> groups, List<PlannedExercise> main) {
    final p = req.profile;
    if ((p.warmupMode == 'off' && !p.stretching) || groups.isEmpty) return const [];
    // 워밍업을 끄고 스트레칭만 켜면 동적 스트레칭만.
    if (p.warmupMode == 'off') {
      final ex = exerciseById('dyn_stretch');
      return ex == null || !ex.canDoWith(req.available) ? const [] : [planWarmup(ex)];
    }
    final mainIds = main.map((e) => e.exerciseId).toSet();
    final mainNames = [for (final e in main) exerciseById(e.exerciseId)?.name ?? ''];
    // 본 운동과 같은 계열(풀업 ↔ 어시스트 풀업, 벤치 ↔ 덤벨 벤치 등)은 워밍업으로 넣지 않는다.
    final mainFamilies = {for (final id in mainIds) motionOf(id)};
    bool sameFamily(Exercise ex) {
      if (mainIds.contains(ex.id) || mainFamilies.contains(motionOf(ex.id))) return true;
      for (final id in mainIds) {
        if (id.contains(ex.id) || ex.id.contains(id)) return true;
      }
      for (final n in mainNames) {
        if (n.isNotEmpty && (n.contains(ex.name) || ex.name.contains(n))) return true;
      }
      return false;
    }
    final ids = <String>[];
    // 활성화 워밍업은 그 날 부위를 다 하지 않는다. 총 운동 시간에 맞춰 몇 개만:
    // 50분 미만은 없음(본 운동 첫 세트가 가벼운 램프 세트라 그걸로 충분), 90분 미만 1개, 130분 미만 2개, 그 이상 3개.
    // 부위는 랜덤이되 전날 안 한 부위를 먼저, 부위마다 1개씩 돌아가며 뽑는다.
    final rnd = Random(req.seed ?? (req.now ?? DateTime.now()).millisecondsSinceEpoch ~/ 86400000);
    final cap = activationCap(req.minutesBudget);
    final major = groups.where((g) => g != MuscleGroup.cardio).toList()..shuffle(rnd);
    major.sort((a, b) => (req.yesterdayGroups.contains(a) ? 1 : 0) - (req.yesterdayGroups.contains(b) ? 1 : 0));
    final chosenGroups = major.take(cap).toList();
    // 활성화 워밍업은 부위당 1개까지(등 하나만 하는 날에 워밍업 3개가 본 운동 힘을 빼지 않게).
    final perGroupCap = min(cap, chosenGroups.length);
    final perGroup = <String>[];
    final pools = [
      for (final g in chosenGroups)
        [
          for (final id in p.warmupByGroupIds[g.name] ?? const <String>[])
            if (exerciseById(id) case final ex?)
              if (ex.canDoWith(req.available) && !sameFamily(ex) && !excludedByInjury(ex, req.injuries)) id,
        ]..shuffle(rnd),
    ];
    // 부위마다 1개씩만(어깨·팔에 고른 워밍업이 없다고 등 워밍업으로 그 자리를 채우지 않는다).
    for (final q in pools) {
      if (perGroup.length >= perGroupCap) break;
      final id = q.where((id) => !perGroup.contains(id)).firstOrNull;
      if (id != null) perGroup.add(id);
    }
    if (p.warmupMode == 'custom' && (p.warmupIds.isNotEmpty || perGroup.isNotEmpty)) {
      for (final id in [...p.warmupIds, ...perGroup]) {
        if (!ids.contains(id)) ids.add(id);
      }
    } else {
      if (p.stretching) ids.add('dyn_stretch');
      for (final g in chosenGroups) {
        var n = 0;
        for (final id in warmupByGroup[g] ?? const <String>[]) {
          if (n >= 1 || ids.length >= 1 + cap) break;
          final ex = exerciseById(id);
          if (ex == null || ids.contains(id) || sameFamily(ex) || !ex.canDoWith(req.available)) continue;
          if (excludedByInjury(ex, req.injuries)) continue;
          ids.add(id);
          n++;
        }
      }
    }
    final out = <PlannedExercise>[];
    for (final id in ids) {
      final ex = exerciseById(id);
      if (ex == null || !ex.canDoWith(req.available) || sameFamily(ex)) continue;
      if (!p.stretching && stretchIds.contains(id)) continue;
      out.add(planWarmup(ex));
    }
    return out;
  }

  /// 시간에 따른 활성화 워밍업 운동 수(스트레칭 제외). 시간이 적으면 본 세트 위주로.
  static int activationCap(int minutes) => minutes < 50 ? 0 : minutes < 90 ? 1 : minutes < 130 ? 2 : 3;

  /// 운동 하나를 워밍업으로 처방: 유산소는 짧게 1세트, 나머지는 작업 중량의 절반으로 2세트.
  /// 워밍업 칸의 교체·추가에도 쓴다.
  PlannedExercise planWarmup(Exercise ex) {
    final eq = ex.pickEquipment(req.available);
    if (ex.loadType == LoadType.cardio) {
      return PlannedExercise(
        exerciseId: ex.id,
        equipmentType: eq,
        restSeconds: 0,
        sets: [SetEntry(targetReps: ex.repRange[0], targetWeight: 0)],
        note: '워밍업',
        warmup: true,
      );
    }
    final base = _plan(ex);
    final w = base.topSet.targetWeight;
    final step = req.stepFor(ex, eq);
    // 지난번 워밍업에서 실제로 든 무게가 있으면 그대로, 없으면 작업 중량의 절반.
    final learned = req.profile.warmupWeights[ex.id];
    final light = learned != null && learned > 0
        ? learned
        : w > 0
            ? max(step, LoadEstimator.roundTo(w * 0.5, step))
            : 0.0;
    return PlannedExercise(
      exerciseId: ex.id,
      equipmentType: eq,
      restSeconds: 30,
      sets: List.generate(req.profile.warmupSets.clamp(1, 5), (_) => SetEntry(targetReps: ex.repRange[1], targetWeight: light)),
      note: '워밍업 · 가볍게',
      warmup: true,
    );
  }

  /// 운동 구역: 'upper'(웨이트 상체) · 'lower'(웨이트 하체) · 'abs' · 'cardio'.
  static String sectionOf(PlannedExercise p) {
    if (p.warmup) return stretchIds.contains(p.exerciseId) ? 'stretch' : 'warmup';
    final ex = exerciseById(p.exerciseId);
    if (ex == null) return 'upper';
    if (ex.loadType == LoadType.cardio) return 'cardio';
    final g = p.effectiveGroup;
    if (g == MuscleGroup.abs) return 'abs';
    if (g == MuscleGroup.legs) return 'lower';
    return 'upper';
  }

  static const sectionKeys = ['upper', 'lower', 'abs', 'cardio'];
  static const sectionLabels = {'stretch': '스트레칭', 'warmup': '워밍업', 'upper': '웨이트 · 상체', 'lower': '웨이트 · 하체', 'abs': '복근', 'cardio': '유산소'};
  static String sectionLabel(String key) => sectionLabels[key] ?? key;

  /// 세션 정렬. 구역은 프로필의 [UserProfile.sectionOrder] 순서, 웨이트 구역 안은
  /// 기본적으로 복합(고중량) → 고립 순서(덜 힘든 순서)이되, 사용자가 직접 바꾼 적이 있으면
  /// 그때 학습한 부위/운동 순위([UserProfile.groupRank], [UserProfile.exerciseRank])를 우선한다.
  static List<PlannedExercise> orderForSession(List<PlannedExercise> picked, UserProfile p) {
    final bySec = <String, List<PlannedExercise>>{};
    for (final e in picked) {
      (bySec[sectionOf(e)] ??= []).add(e);
    }
    final order = sectionSequence(p.sectionOrder);
    final out = <PlannedExercise>[];
    for (final k in order) {
      final list = bySec[k] ?? const [];
      out.addAll(k == 'upper' || k == 'lower' ? orderWeights(list, p) : list);
    }
    return out;
  }

  /// 이미 있는 루틴을 구역 순서만 바꿔 다시 정렬(구역 안 순서는 그대로).
  /// 하루 구역 순서: 스트레칭은 맨 처음, 그다음 사용자 구역 순서, 워밍업은 첫 웨이트 구역 바로 앞.
  static List<String> sectionSequence(List<String> sectionOrder) {
    final order = [...sectionOrder, for (final k in sectionKeys) if (!sectionOrder.contains(k)) k];
    final firstWeight = order.indexWhere((k) => k == 'upper' || k == 'lower');
    order.insert(firstWeight < 0 ? 0 : firstWeight, 'warmup');
    return ['stretch', ...order];
  }

  static List<PlannedExercise> sortSections(List<PlannedExercise> list, List<String> sectionOrder) {
    final order = sectionSequence(sectionOrder);
    final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
    indexed.sort((a, b) {
      final c = order.indexOf(sectionOf(a.$2)).compareTo(order.indexOf(sectionOf(b.$2)));
      return c != 0 ? c : a.$1 - b.$1;
    });
    return [for (final e in indexed) e.$2];
  }

  static List<PlannedExercise> orderWeights(List<PlannedExercise> list, UserProfile p) {
    if (list.length < 2) return list;
    bool isCompound(PlannedExercise e) => exerciseById(e.exerciseId)?.compound ?? false;
    MuscleGroup groupOf(PlannedExercise e) => e.effectiveGroup;
    // 기본 효율 순서: 복합 → 큰 근육(하체·등·가슴 > 어깨 > 팔) → 프리웨이트(바벨·덤벨) 먼저.
    const sizeRank = {
      MuscleGroup.legs: 0, MuscleGroup.back: 1, MuscleGroup.chest: 2,
      MuscleGroup.shoulder: 3, MuscleGroup.arms: 4, MuscleGroup.abs: 5, MuscleGroup.cardio: 6,
    };
    bool isFree(PlannedExercise e) => const {
          EquipmentType.barbell, EquipmentType.dumbbell, EquipmentType.ezBar, EquipmentType.trapBar,
          EquipmentType.kettlebell, EquipmentType.safetySquatBar, EquipmentType.squatRack, EquipmentType.flatBench,
          EquipmentType.inclineBench, EquipmentType.declineBench,
        }.contains(e.equipmentType);
    final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
    indexed.sort((a, b) {
      final ca = isCompound(a.$2) ? 0 : 1, cb = isCompound(b.$2) ? 0 : 1;
      if (ca != cb) return ca - cb;
      final ga = sizeRank[groupOf(a.$2)] ?? 9, gb = sizeRank[groupOf(b.$2)] ?? 9;
      if (ga != gb) return ga - gb;
      final fa = isFree(a.$2) ? 0 : 1, fb = isFree(b.$2) ? 0 : 1;
      if (fa != fb) return fa - fb;
      return a.$1 - b.$1;
    });
    final base = [for (final e in indexed) e.$2];
    // 학습한 순위가 하나도 없으면 기본 효율 순서(복합 → 고립) 그대로.
    final learned = list.any((e) => p.exerciseRank.containsKey(e.exerciseId) || p.groupRank.containsKey(groupOf(e).name));
    if (!learned) return base;
    final groups = <MuscleGroup>[];
    for (final e in base) {
      if (!groups.contains(groupOf(e))) groups.add(groupOf(e));
    }
    double gRank(MuscleGroup g) => p.groupRank[g.name] ?? (groups.indexOf(g) / max(1, groups.length - 1));
    double eRank(int i, PlannedExercise e) => p.exerciseRank[e.exerciseId] ?? (i / max(1, base.length - 1));
    final keyed = <(double, int, PlannedExercise)>[
      for (var i = 0; i < base.length; i++) (gRank(groupOf(base[i])) * 10 + eRank(i, base[i]), i, base[i]),
    ];
    keyed.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    return [for (final k in keyed) k.$3];
  }

  bool _shouldAppendCardio(List<MuscleGroup> groups) {
    // 하체 날엔 기본적으로 유산소를 붙이지 않는다(회복 우선). 프로필에서 켜면 하체 날에도 붙인다.
    // 전신 날(큰 부위 4개 이상)은 하체 '날'이 아니므로 유산소를 붙인다.
    if (!groups.contains(MuscleGroup.legs) || req.profile.cardioOnLegDays) return true;
    return groups.where((g) => g.isMajor).length >= 4;
  }

  static int _exercisesPerGroup(int groupCount) => switch (groupCount) {
        <= 1 => 5,
        2 => 4,
        3 => 3,
        4 => 2,
        _ => 1,
      };

  int _costSec(PlannedExercise p, Exercise ex) {
    var total = _transitionSec;
    for (final s in p.sets) {
      total += _workSeconds(s.targetReps, ex.unilateral || p.oneSide) + p.restSeconds;
    }
    return total - p.restSeconds; // 마지막 세트 뒤 휴식은 전환 시간에 포함
  }

  PlannedExercise _minSets(PlannedExercise p) => p.copyWith(
        sets: p.sets.take(2).toList(),
        note: '${p.note ?? ''} · 시간이 짧아 2세트'.trim(),
      );

  PlannedExercise? _trim(PlannedExercise p, int remainingSec, Exercise ex) {
    var sets = List<SetEntry>.from(p.sets);
    while (sets.length > 2) {
      sets.removeLast();
      final t = p.copyWith(
        sets: sets,
        note: '${p.note ?? ''} · 시간 맞춰 세트 축소'.trim(),
      );
      if (_costSec(t, ex) <= remainingSec) return t;
    }
    return null;
  }

  Exercise? _best(
    MuscleGroup g,
    List<PlannedExercise> picked,
    Set<String> usedEmphasis,
    EquipmentType? lastEquipment,
    List<MuscleGroup> dayGroups,
  ) {
    final pickedIds = picked.map((p) => p.exerciseId).toSet();
    final pickedFamilies = {for (final id in pickedIds) motionOf(id)};
    final avoidFamilies = {for (final id in req.avoidIds) familyOf(id)};
    final lastFamilies = {for (final id in req.lastDayIds) familyOf(id)};
    final now = req.now ?? DateTime.now();
    final armsHint = g == MuscleGroup.arms ? armsEmphasisFor(dayGroups) : const <String>[];
    final shoulderHint = g == MuscleGroup.shoulder ? shoulderEmphasisFor(dayGroups, req.profile) : const <String>[];
    final compoundCount = picked.where((p) {
      final e = exerciseById(p.exerciseId);
      return e != null && e.group == g && e.compound;
    }).length;
    final hasPrimaryCompound = compoundCount > 0;

    Exercise? best;
    var bestScore = double.negativeInfinity;
    for (final ex in exercisesOf(g)) {
      if (ex.warmupOnly || ex.activity || _reserved.contains(ex.id)) continue;
      // 같은 운동은 물론 같은 계열(딥스 ↔ 트라이셉스 딥스 등)도 한 세션에 두 번 넣지 않는다.
      if (pickedIds.contains(ex.id) || pickedFamilies.contains(motionOf(ex.id))) continue;
      // 기록이 없고 빈 바조차 무거울 것 같은 바벨 운동은 넣지 않는다(덤벨·머신 대안이 고른다).
      if (req.tooHeavyIds.contains(ex.id) || (req.progress[ex.id] == null && _estimator.barTooHeavy(ex, req.available))) continue;
      // 직전 운동일에 한 운동·같은 계열(레그 컬 ↔ 라잉 레그 컬)은 웬만하면 피한다.
      final repeatPenalty = req.avoidIds.contains(ex.id)
          ? 6.0
          : avoidFamilies.contains(familyOf(ex.id))
              ? 5.0
              : 0.0;
      final lastPenalty = lastFamilies.contains(familyOf(ex.id)) ? 8.0 : 0.0;
      if (!ex.canDoWith(req.available)) continue;
      // 직접 등록한 운동은 그 기구가 있는 곳에서만.
      if (ex.machineName != null && !(req.machines[ex.equipment.first]?.contains(ex.machineName) ?? false)) continue;
      if (excludedByInjury(ex, req.injuries)) continue;

      var score = ex.priority * 2.0;
      // 주의 부위에 부담 가는 운동은 넣을 수는 있지만 덜 부담되는 운동을 먼저.
      if (cautionHits(ex, req.cautions).isNotEmpty) score -= 2.5;
      // 부위마다 첫 운동은 복합운동, 이후엔 고립을 섞는다. 같은 부위 복합운동은 최대 2개
      // (등·가슴·하체를 90분 넘게 하는 날은 3개: 머신만 하지 않고 바벨 메인을 넣을 자리).
      final big = g == MuscleGroup.back || g == MuscleGroup.chest || g == MuscleGroup.legs;
      if (ex.compound && compoundCount >= (big && req.minutesBudget >= 90 ? 3 : 2)) continue;
      // 두 번째 복합운동은 첫 번째와 주 타깃이 달라야 한다(덤벨 벤치 + 바벨 벤치 같은 중복 방지).
      if (ex.compound && hasPrimaryCompound && ex.emphasis.isNotEmpty && usedEmphasis.contains(ex.emphasis.first)) {
        continue;
      }
      score += ex.compound ? (hasPrimaryCompound ? -1.0 : 3.0) : (hasPrimaryCompound ? 1.0 : -1.0);
      // 메인 리프트: 등·가슴·하체 날에 아직 바벨 복합운동이 없으면 바벨(데드리프트·바벨 로우·벤치·스쿼트)을 먼저.
      // (다이어트 목표는 아래에서 바벨을 따로 줄인다.)
      if (big && ex.compound && ex.loadType == LoadType.barbell && ex.priority >= 2 && req.profile.goal != TrainingGoal.fatLoss) {
        final hasBarbell = picked.any((p) {
          final e = exerciseById(p.exerciseId);
          return e != null && e.group == g && e.compound && e.loadType == LoadType.barbell;
        });
        if (!hasBarbell) score += 3.0;
      }

      // 요구사항 8: 오래 안 한 운동 우선.
      final prog = req.progress[ex.id];
      var lastAt = prog?.lastPerformed;
      final other = req.lastDone[ex.id];
      if (other != null && (lastAt == null || other.isAfter(lastAt))) lastAt = other;
      if (lastAt == null) {
        score += 2.5; // 처음 하는 운동
      } else {
        final days = now.difference(lastAt).inDays;
        score += min(3.0, days / 7.0); // 1주마다 +1, 최대 +3
        if (days <= 2) score -= 2.0;
      }

      // 요구사항 9: 아직 안 다룬 세부 타깃(등 하부·윗가슴 등)에 보너스.
      final fresh = ex.emphasis.where((e) => !usedEmphasis.contains(e)).length;
      score += fresh * 1.0;
      if (fresh == 0 && ex.emphasis.isNotEmpty) score -= 3.0; // 같은 포인트만 때리는 중복 운동 회피

      // 팔: 밀기 날엔 삼두, 당기기 날엔 이두를 우선.
      if (armsHint.isNotEmpty) {
        final match = ex.emphasis.any((e) => armsHint.any(e.contains));
        score += match ? 3.0 : -4.0;
      }
      // 어깨 나눠 하기: 가슴 날엔 전면·측면(프레스·레이즈, 후면 운동 빼기), 등 날엔 후면(리어 델트·비하인드 넥).
      if (shoulderHint.isNotEmpty) {
        final rearOnPush = shoulderHint.first == '전면' && ex.emphasis.isNotEmpty && ex.emphasis.first.contains('후면');
        final match = !rearOnPush && ex.emphasis.any((e) => shoulderHint.any(e.contains));
        score += match ? 4.0 : -4.0;
        if (shoulderHint.first == '후면' && ex.id == 'behind_neck') score += 2.0;
      }

      // 같은 기구 연속 사용은 동선/점유 측면에서 약한 페널티.
      final eq = ex.pickEquipment(req.available);
      if (lastEquipment != null && eq == lastEquipment && eq != EquipmentType.dumbbell) {
        score -= 0.7;
      }
      // 다이어트 목표: 무거운 바벨 복합운동(스쿼트·데드·벤치 등)보다 머신·케이블·덤벨·맨몸 위주로.
      // 여성은 더 강하게(바벨 운동이 자주 나와 '헬스 위주'가 되지 않게).
      if (req.profile.goal == TrainingGoal.fatLoss) {
        final female = req.profile.sex == Sex.female;
        if (ex.loadType == LoadType.barbell) score -= female ? 4.0 : 2.5;
        if (ex.loadType == LoadType.machine || ex.loadType == LoadType.cable) score += 1.0;
        if (ex.loadType == LoadType.dumbbell || ex.loadType == LoadType.bodyweight) score += female ? 1.0 : 0.5;
      }
      // 본세트는 머신·케이블·프리웨이트 위주. 풀업·딥스 같은 맨몸 운동과 그 보조 머신(어시스트 풀업·딥스)은
      // 웬만하면 빼고, 선호도가 높거나 대안이 없을 때만 들어간다(복근은 예외).
      // 단, 다이어트·근력 목표 여성에겐 보조 머신이 흔한 본운동이라 감점하지 않는다.
      if (g.isMajor && ex.refLift == RefLift.bodyweight && ex.loadType != LoadType.cardio) {
        final assistOk = ex.loadType == LoadType.machine &&
            req.profile.sex == Sex.female &&
            (req.profile.goal == TrainingGoal.fatLoss || req.profile.goal == TrainingGoal.strength);
        if (!assistOk) score -= 4.0;
      }
      // 초급자는 머신/덤벨 비중을 높인다.
      if (req.profile.level == TrainingLevel.beginner &&
          (ex.loadType == LoadType.machine || ex.loadType == LoadType.cable)) {
        score += 0.5;
      }
      score -= repeatPenalty + lastPenalty;
      // 같은 동작을 전용 머신과 케이블(멀티스테이션)로 다 할 수 있으면 전용 머신을 먼저.
      // 머신이 없으면 케이블(멀티스테이션)이 그 자리를 대신한다.
      if (eq == EquipmentType.cableMachine || eq == EquipmentType.functionalTrainer) {
        final machineSibling = familySiblings(ex.id).any((id) {
          final s = exerciseById(id);
          return s != null && s.loadType == LoadType.machine && s.canDoWith(req.available) && !excludedByInjury(s, req.injuries);
        });
        if (machineSibling) score -= 4.0;
      }
      // 데이터 기반 첨삭: 아직 회복 안 된 근육(70% 미만)을 주동근으로 쓰면 감점, 부족한 근육이면 가점.
      if (req.recovery.isNotEmpty || req.boost.isNotEmpty) {
        final mm = musclesFor(ex);
        for (final m in mm.primary) {
          final r = req.recovery[m];
          if (r != null && r < 0.7) score -= (0.7 - r) * 8;
          if (req.boost.contains(m)) score += 1.5;
        }
      }
      // 교체·추가·삭제 이력으로 배운 선호도. 안 하는 사람도 많은 운동은 선호가 없으면 덜 넣는다.
      final pref = (req.prefOverride ?? req.profile.exercisePref)[ex.id] ?? 0;
      score += pref * 1.5;
      if (ex.niche && pref <= 0) score -= 2.0;
      score += _rng.nextDouble() * 0.6; // 동점 깨기 + 약간의 변화

      if (score > bestScore) {
        bestScore = score;
        best = ex;
      }
    }
    return best;
  }

  /// 특정 운동 하나를 현재 프로필·기록 기준으로 처방(세트·횟수·무게). 추가/교체에 쓴다.
  PlannedExercise planExercise(Exercise ex) => _plan(ex);

  /// 가장 오래 안 쓴 기구(한 번도 안 쓴 기구가 먼저, 같으면 목록 순서).
  String _leastRecent(List<String> ms) {
    var best = ms.first;
    DateTime? bestAt = req.machineLastUsed[best];
    for (final m in ms.skip(1)) {
      final at = req.machineLastUsed[m];
      if (bestAt == null) break;
      if (at == null || at.isBefore(bestAt)) {
        best = m;
        bestAt = at;
      }
    }
    return best;
  }

  PlannedExercise _plan(Exercise ex) {
    final level = req.profile.level;
    final prog = req.progress[ex.id];
    var equipment = ex.pickEquipment(req.available);
    // 주로 쓰는 기구가 다른 종류(예: 원암 랫풀다운을 엠토쳐 와이드 풀다운에서)면 그 종류로.
    // 직접 고른 기구가 1순위, 없으면 기록상 가장 많이 쓴 기구.
    // 직접 고른 기구가 1순위, 없으면 기록상 가장 많이 쓴 기구(기구 종류를 정할 때).
    // 같은 종류 안에서 몇 번 기구를 쓸지는 아래에서: 직접 고른 기구 → 가장 오래 안 쓴 기구.
    final pref = req.profile.machinePref[ex.id];
    final fav = pref ?? prog?.favoriteMachine;
    if (fav != null && !(req.machines[equipment]?.contains(fav) ?? false)) {
      for (final t in ex.equipment) {
        if (req.available.contains(t) && (req.machines[t]?.contains(fav) ?? false)) {
          equipment = t;
          break;
        }
      }
    }
    final rule = restRules[ex.group]!;

    var reps = prog?.targetReps ?? LoadEstimator.targetReps(ex, level, req.profile.goal);
    var sets = LoadEstimator.setsFor(ex, level, req.profile.goal);
    // 내 정보에서 정한 기본 세트 수가 있으면 그걸로(유산소 제외).
    final mainSets = req.profile.mainSets;
    if (mainSets != null && ex.loadType != LoadType.cardio) sets = mainSets.clamp(1, 8);
    if (req.intensityFactor < 0.95) {
      sets = max(2, (sets * req.intensityFactor).round());
    }
    // 데이터 기반 첨삭: 주동근이 60% 미만 회복이면 한 세트 줄이고 무게도 살짝 낮춘다.
    var tired = false;
    if (req.recovery.isNotEmpty) {
      final mm = musclesFor(ex);
      tired = mm.primary.any((m) => (req.recovery[m] ?? 1) < 0.6);
      if (tired) sets = max(2, sets - 1);
    }

    final step = req.stepFor(ex, equipment);
    // 같은 종류 기구가 여러 대면 지난번에 쓴 기구, 아니면 대표 기구. 그 기구에서의 무게가 있으면 그걸로.
    final ms = req.machines[equipment] ?? const <String>[];
    // 한 대뿐이어도 기구 이름을 붙여 둔다: 헬스장·기구가 바뀌면 무게를 따로 기억하게.
    final machine = ms.isEmpty
        ? null
        : ex.machineName != null && ms.contains(ex.machineName)
            ? ex.machineName
            : pref != null && ms.contains(pref)
                ? pref
                : ms.length > 1 && req.machineLastUsed.isNotEmpty
                ? _leastRecent(ms)
                : fav != null && ms.contains(fav)
                ? fav
                : (prog?.lastMachine != null && ms.contains(prog!.lastMachine) ? prog.lastMachine : ms.first);
    final machineWeight = machine == null ? null : prog?.machineWeights[equipment.weightKey(machine)];
    // 이 기구 기록은 없고 다른 기구에서 쌓은 무게만 있으면 '처음 쓰는 기구'로 알려 준다.
    final otherMachine = (machineWeight == null || machineWeight <= 0) &&
            equipment.perMachine &&
            machine != null &&
            prog != null &&
            prog.workingWeight > 0 &&
            prog.lastMachine != null &&
            prog.lastMachine != machine
        ? prog.lastMachine
        : null;
    double weight;
    if (machineWeight != null && machineWeight > 0) {
      weight = machineWeight;
    } else if (prog != null && prog.workingWeight > 0) {
      weight = prog.workingWeight;
    } else {
      weight = _estimator.initialWeight(ex, reps,
          maxWeightKg: req.equipmentMax[equipment]);
    }
    // 지난번에 기준보다 훨씬 무겁게(횟수는 적게) 들었으면 그 세트를 오늘 횟수로 환산한 무게로.
    // 실패·정체기로 10% 낮춘 무게를 되돌리지 않게 30% 넘게 차이 날 때만.
    final lm = prog?.lastMachine;
    final sameGear = lm == null || machine == null || lm == machine || (!equipment.perMachine && !prog!.machineWeights.containsKey(lm));
    if (prog != null && weight > 0 && step > 0 && sameGear && !ex.assisted) {
      var fromLast = LoadEstimator.roundTo(prog.lastSetsAt(reps), step);
      final cap = req.equipmentMax[equipment];
      if (cap != null && cap > 0 && fromLast > cap) fromLast = cap;
      if (fromLast > weight * 1.3) weight = fromLast;
    }
    if (req.intensityFactor < 0.95 && weight > 0) {
      weight = LoadEstimator.roundTo(ex.scaleLoad(weight, 0.95), step);
    }
    if (req.loadFactor != 1.0 && weight > 0) {
      weight = max(step, LoadEstimator.roundTo(ex.scaleLoad(weight, req.loadFactor), step));
    }
    // 기구 단위(핀 5kg 등)에 맞춰 마지막으로 한 번 더 정렬.
    if (weight > 0 && step > 0) weight = max(step, LoadEstimator.roundTo(weight, step));
    // 컨디션이 안 좋은 날(무게 ↓)은 횟수를 2회 늘려 볼륨을 일부 보전하고, 좋은 날은 그대로.
    if (req.loadFactor < 0.85 && ex.loadType != LoadType.cardio && ex.loadType != LoadType.bodyweight) {
      reps = min(ex.repRange[1] + 2, reps + 2);
    }

    // 주의 부위: 무게 60%, 횟수 ↑, 세트 -1 — 통증 없는 범위에서 재활 느낌으로.
    final careful = cautionHits(ex, req.cautions);
    if (careful.isNotEmpty && ex.loadType != LoadType.cardio) {
      if (weight > 0) weight = max(step > 0 ? step : 0.0, LoadEstimator.roundTo(ex.scaleLoad(weight, 0.6), step));
      if (ex.loadType != LoadType.bodyweight) reps = min(20, max(reps, ex.repRange[1]) + 3);
      sets = max(2, sets - 1);
    }

    final rest = ((ex.compound ? rule.compoundRestSec : rule.isolationRestSec) *
            LoadEstimator.restFactor(req.profile.goal))
        .round();
    final baseNote = prog == null
        ? '처음 하는 운동 · ${ex.emphasis.join(', ')}'
        : prog.lastPerformed == null
            ? ex.emphasis.join(', ')
            : '마지막 수행 ${(req.now ?? DateTime.now()).difference(prog.lastPerformed!).inDays}일 전 · ${ex.emphasis.join(', ')}';
    if (tired && weight > 0 && careful.isEmpty) weight = max(step > 0 ? step : 0.0, LoadEstimator.roundTo(ex.scaleLoad(weight, 0.9), step));
    // 보조 장비(벨트·스트랩 등)를 차면 걸리는 운동은 무게를 조금 더. 주의 부위를 보호하는 장비면 주의 감량도 덜.
    final gear = weight > 0 ? gearPct(ex, req.profile.gear, req.cautions) : 0;
    if (gear > 0) weight = gearScale(weight, 100, 100 + gear, step);
    final firstHere = otherMachine == null ? '' : '이 기구는 처음 · 무게는 $otherMachine 기준, 1세트 해 보고 맞춰요 · ';
    final note = firstHere + (careful.isEmpty
        ? (tired ? '회복 중인 근육 · 세트 -1, 무게 90% · $baseNote' : baseNote)
        : '⚠ ${careful.map((i) => i.label).join('·')} 주의 · 가볍게, 3초 천천히 내리기, 아프면 바로 중단 · $baseNote');

    return PlannedExercise(
      exerciseId: ex.id,
      equipmentType: equipment,
      restSeconds: rest,
      sets: setScheme(ex, prog, sets, reps, weight, step, straight: careful.isNotEmpty),
      note: note,
      machine: machine,
    )
      ..grip = prog?.lastGrip != null && gripFor(ex.id, equipment) != null ? prog!.lastGrip : null
      ..oneSide = (prog?.lastOneSide ?? false) && canDoOneSide(ex)
      ..gearPct = gear;
  }

  /// 세트별 무게·횟수 배치. [top]은 본 세트 무게, [reps]는 본 세트 횟수.
  /// - 지난번 기록이 있으면 그때 세트별 무게 비율(본 세트 대비)과 횟수 차이를 그대로 따라간다.
  ///   지난번 그 세트에서 목표 횟수를 못 채웠으면 그 세트 무게는 올리지 않는다.
  /// - 기록이 없으면 램프업: 앞 세트는 가볍게(횟수 조금 ↑) 시작해 본 세트 무게로 올라간다.
  /// - 맨몸·유산소·주의 부위([straight])는 같은 무게로.
  static List<SetEntry> setScheme(Exercise ex, ExerciseProgress? prog, int n, int reps, double top, double step,
      {bool straight = false}) {
    List<SetEntry> flat() => List.generate(n, (_) => SetEntry(targetReps: reps, targetWeight: top));
    if (straight || ex.assisted || n < 2 || top <= 0 || step <= 0 || ex.loadType == LoadType.cardio || ex.loadType == LoadType.bodyweight) {
      return flat();
    }
    double r(double w) => min(top, max(step, LoadEstimator.roundTo(w, step)));
    final last = prog?.lastSets ?? const <SetRecord>[];
    final lastTop = last.fold<double>(0, (a, s) => max(a, s.weight));
    if (last.length >= 2 && lastTop > 0) {
      final topTarget = last.lastWhere((s) => s.weight == lastTop).target;
      return List.generate(n, (i) {
        final s = last[(i * (last.length - 1) / (n - 1)).round()];
        var w = r(top * s.weight / lastTop);
        if (!s.hit && s.weight < lastTop) w = min(w, r(s.weight));
        return SetEntry(targetReps: max(1, reps + s.target - topTarget), targetWeight: w);
      });
    }
    // 기본 램프업: (본 세트 대비 무게, 더할 횟수)
    final ramp = ex.compound
        ? switch (n) { 2 => [(0.9, 1)], 3 => [(0.85, 2)], _ => [(0.8, 2), (0.9, 1)] }
        : (n >= 3 ? [(0.9, 2)] : const <(double, int)>[]);
    return List.generate(n, (i) {
      if (i < ramp.length) {
        final (pct, plus) = ramp[i];
        final w = r(top * pct);
        return SetEntry(targetReps: w < top ? reps + plus : reps, targetWeight: w);
      }
      return SetEntry(targetReps: reps, targetWeight: top);
    });
  }

  /// 유산소 기구 강도: 진행 기록이 있으면 그 레벨, 없으면 숙련도·목표별 시작값.
  static int? cardioLevelFor(Exercise ex, UserProfile p, ExerciseProgress? prog) {
    final spec = cardioLevels[ex.id];
    if (spec == null) return null;
    final l = prog?.level ?? spec.startFor(p.level, p.goal);
    return l.clamp(spec.min, spec.max);
  }

  /// 유산소 두 번째 값(속도): 지난번에 한 값, 없으면 숙련도별 시작값.
  static int? cardioSpeedFor(Exercise ex, UserProfile p, ExerciseProgress? prog) {
    final sp = cardioLevels[ex.id]?.second;
    if (sp == null) return null;
    return (prog?.speed ?? sp.startFor(p.level, p.goal)).clamp(sp.min, sp.max);
  }

  /// 운동 구성은 그대로 두고 세트 수만 늘리고 줄여 [minutes]에 맞춘다.
  /// 줄일 땐 세트가 가장 많은 운동(같으면 뒤쪽)부터 한 세트씩, 운동당 2세트까지.
  /// 그래도 넘치고 [canDrop]이면 뒤쪽 근력 운동을 뺀다.
  /// 늘릴 땐 앞 운동부터 한 세트씩 돌아가며(운동당 6세트까지).
  /// 늘릴 때는 운동당 [maxSets]세트까지만(원래 더 많던 운동은 그대로). 더 남는 시간은 운동 추가로 채운다.
  static List<PlannedExercise> fitSets(List<PlannedExercise> plan, int minutes,
      {bool grow = true, bool shrink = true, bool canDrop = true, int maxSets = 4}) {
    final out = List.of(plan);
    final orig = [for (final p in out) p.sets.length];
    bool editable(PlannedExercise p) {
      if (p.warmup || p.skipMine || p.sets.isEmpty) return false;
      final ex = exerciseById(p.exerciseId);
      return ex != null && ex.loadType != LoadType.cardio;
    }

    PlannedExercise withSets(PlannedExercise p, List<SetEntry> sets) {
      final f = p.fresh;
      return p.copyWith(sets: sets)
        ..fatiguePct = p.fatiguePct
        ..fresh = f == null || f.isEmpty ? null : [for (var i = 0; i < sets.length; i++) i < f.length ? f[i] : f.last];
    }

    if (shrink) {
      while (estimateMinutes(out) > minutes) {
        var i = -1;
        for (var k = 0; k < out.length; k++) {
          final p = out[k];
          if (!editable(p) || p.sets.length <= 2 || p.sets.last.completed) continue;
          if (i < 0 || p.sets.length >= out[i].sets.length) i = k;
        }
        if (i >= 0) {
          out[i] = withSets(out[i], out[i].sets.sublist(0, out[i].sets.length - 1));
          continue;
        }
        if (!canDrop || out.where(editable).length <= 1) break;
        final j = out.lastIndexWhere((p) => editable(p) && !p.anyCompleted);
        if (j < 0) break;
        out.removeAt(j);
        orig.removeAt(j);
      }
    }
    if (grow) {
      var grew = true;
      while (grew) {
        grew = false;
        for (var i = 0; i < out.length; i++) {
          final p = out[i];
          if (!editable(p) || p.sets.length >= max(maxSets, orig[i])) continue;
          final last = p.sets.last;
          final next = withSets(p, [
            ...p.sets,
            SetEntry(targetReps: last.targetReps, targetWeight: last.targetWeight, level: last.level, speed: last.speed),
          ]);
          final trial = List.of(out)..[i] = next;
          if (estimateMinutes(trial) > minutes) continue;
          out[i] = next;
          grew = true;
        }
      }
    }
    return out;
  }

  /// 세션의 총 예상 시간(분).
  static int estimateMinutes(List<PlannedExercise> plan) {
    var sec = _overheadMin * 60;
    for (var k = 0; k < plan.length; k++) {
      final p = plan[k];
      // 워밍업은 고정 준비 시간(_overheadMin)에 포함. 파트너 날 '나만 빼기'한 운동은 내 시간에서 뺀다.
      if (p.warmup || p.skipMine) continue;
      final ex = exerciseById(p.exerciseId);
      if (ex == null) continue;
      if (ex.loadType == LoadType.cardio) {
        sec += p.sets.fold<int>(0, (a, s) => a + s.effectiveReps) * 60 + 60;
        continue;
      }
      sec += _transitionSec;
      for (final s in p.sets) {
        sec += _workSeconds(s.targetReps, ex.unilateral || p.oneSide) + p.restSeconds;
      }
      sec -= p.restSeconds;
      // 슈퍼세트: 다음 운동으로 바로 넘어가니 이 운동의 세트 사이 휴식은 없다(묶음 마지막 운동만 쉼).
      if (p.superset != null && k + 1 < plan.length && plan[k + 1].superset == p.superset) {
        sec -= p.restSeconds * (p.sets.length - 1);
      }
    }
    return (sec / 60).ceil();
  }
}
