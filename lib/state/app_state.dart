/// 앱 전역 상태. 저장소를 메모리에 올려두고 변경 시마다 저장한다.
library;

import '../engine/alcohol.dart';
import '../engine/fatigue.dart';
import '../engine/gear.dart';
import '../engine/recovery.dart';
import '../engine/plan_overview.dart';
import '../engine/plateau.dart';
import '../engine/training_style.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show GlobalKey, ScaffoldMessengerState, SnackBar, Text;

import '../core/store.dart';
import '../data/catalog.dart';
import '../engine/planner.dart';
import '../engine/progression.dart';
import '../engine/session_generator.dart';
import '../engine/substitute.dart';
import '../models/models.dart';
import '../core/photo_store.dart' as photos;
import '../engine/level_assessor.dart';
import '../engine/load_estimator.dart';
import '../engine/stats.dart';
import '../services/ai_coach.dart';
import '../services/chat.dart';
import '../services/cloud_sync.dart';
import '../services/partner.dart';
import '../services/photo_cloud.dart';
import '../models/official_gym.dart';
import '../services/record_code.dart';
import '../services/routine_share.dart';
import '../services/supa_rows.dart';
import '../services/supa_sync.dart';
import '../engine/rank.dart';

String newId() {
  final r = Random();
  final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final s = List.generate(6, (_) => r.nextInt(36).toRadixString(36)).join();
  return '$t$s';
}

/// 관리자 정리용: 같은 이름 헬스장을 가진 사람들.
class SharedGymGroup {
  SharedGymGroup(this.name);
  final String name;
  final List<SharedGymEntry> entries = [];

  /// 관리자가 대표로 지정한 데이터({owner, ownerName, gymId, name}). 없으면 null.
  Map<String, dynamic>? canonical;
}

class SharedGymEntry {
  SharedGymEntry(this.uid, this.ownerName, this.gymId, this.gymName, this.equipmentCount);
  final String uid, ownerName, gymId, gymName;
  final int equipmentCount;
}

class AppState extends ChangeNotifier {
  AppState(this._store);

  final DataStore _store;
  AppData _data = AppData();
  bool _loaded = false;
  bool _authed = false;

  bool get loaded => _loaded;
  bool get authed => _authed && currentUser != null;
  AppData get data => _data;

  UserProfile? get currentUser => _data.profiles
      .where((p) => p.id == _data.currentUserId)
      .firstOrNull;

  List<UserProfile> get profiles => _data.profiles;
  List<Gym> get gyms => _data.gyms;

  Gym? get activeGym {
    final u = currentUser;
    if (u == null) return null;
    return _data.gyms.where((g) => g.id == u.activeGymId).firstOrNull ??
        _data.gyms.firstOrNull;
  }

  Set<EquipmentType> get availableEquipment =>
      activeGym?.availableTypes ?? {EquipmentType.bodyweight};

  /// 그 날 가는 헬스장(날짜별로 바꿨으면 그것, 아니면 기본 헬스장).
  Gym? gymOf(DayPlan p) => _data.gyms.where((g) => g.id == p.gymId).firstOrNull ?? activeGym;

  Gym? gymById(String? id) => id == null ? null : _data.gyms.where((g) => g.id == id).firstOrNull;

  /// 그 날 헬스장에서 이 운동에 쓰는 실제 기구(등록한 이름·사진). 파트너 헬스장이거나 못 찾으면 null.
  /// 같은 종류가 여러 대면 사진 있는 것 → 브랜드 지정한 것 → 먼저 등록한 것 순.
  GymEquipment? equipmentFor(DayPlan plan, EquipmentType type, {PlannedExercise? pe}) {
    if (type == EquipmentType.bodyweight) return null;
    // 파트너 헬스장이면 그 사람이 등록한 기구 데이터(별칭·무게 단위)를 그대로 쓴다.
    final list = plan.atOtherGym ? plan.venueEquipment : (gymOf(plan)?.equipment ?? const <GymEquipment>[]);
    final exact = list.where((e) => e.type == type).toList();
    var pool = exact.isNotEmpty ? exact : list.where((e) => e.allTypes.contains(type)).toList();
    // 전용 기구가 없으면 그 역할을 하는 기구(멀티스테이션 → 케이블·펙덱 등)로 대신한다.
    if (pool.isEmpty) pool = list.where((e) => e.impliedTypes.contains(type)).toList();
    if (pool.isEmpty) return null;
    if (pe?.machine != null) {
      // 고른 기구는 그 역할을 하는 기구(멀티스테이션의 케이블 등)까지 찾는다.
      final picked = list.where((e) => e.coveredTypes.contains(type) && e.displayName == pe!.machine).firstOrNull;
      if (picked != null) return picked;
    }
    return _ordered(pool).first;
  }

  /// 같은 종류 기구 중 대표 순서: 사진 있는 것 → 브랜드 지정한 것 → 먼저 등록한 것.
  static List<GymEquipment> _ordered(List<GymEquipment> pool) => [
        ...pool.where((e) => e.hasPhoto),
        ...pool.where((e) => !e.hasPhoto && e.brand != null),
        ...pool.where((e) => !e.hasPhoto && e.brand == null),
      ];

  /// 기구 종류 → 그 헬스장의 실제 기구 이름들(대표 순). 같은 종류가 여러 대면 운동마다 기구를 고르고 무게를 따로 기억한다.
  Map<EquipmentType, List<String>> machinesForList(List<GymEquipment> list) {
    final out = <EquipmentType, List<String>>{};
    // 전용 기구 먼저, 그다음 그 역할도 하는 기구(멀티스테이션 → 케이블·랫풀다운 등).
    for (final t in {for (final e in list) ...e.coveredTypes}) {
      final names = <String>[];
      for (final e in [
        ..._ordered(list.where((e) => e.allTypes.contains(t)).toList()),
        ..._ordered(list.where((e) => !e.allTypes.contains(t) && e.coveredTypes.contains(t)).toList()),
      ]) {
        if (!names.contains(e.displayName)) names.add(e.displayName);
      }
      out[t] = names;
    }
    return out;
  }

  Map<EquipmentType, List<String>> machinesForGym(Gym? g) => machinesForList(g?.equipment ?? const []);
  Map<EquipmentType, List<String>> machinesForPlan(DayPlan? p) =>
      p != null && p.atOtherGym ? machinesForList(p.venueEquipment) : machinesForGym(p == null ? activeGym : gymOf(p));

  /// 기구 이름 → 마지막으로 쓴 날(세트를 하나라도 한 날). 같은 종류 기구를 돌아가며 쓰게.
  Map<String, DateTime> get machineLastUsed {
    final out = <String, DateTime>{};
    for (final p in myPlans) {
      for (final e in p.exercises) {
        final m = e.machine;
        if (m == null || e.warmup || !e.anyCompleted) continue;
        final prev = out[m];
        if (prev == null || p.date.isAfter(prev)) out[m] = p.date;
      }
    }
    return out;
  }

  /// 그 날 이 운동으로 고를 수 있는 기구 이름들(2개 이상일 때만 고르기 버튼을 보인다).
  List<String> machineChoices(DayPlan plan, PlannedExercise pe) => machinesForPlan(plan)[pe.equipmentType] ?? const [];

  /// 이 운동에 쓸 기구를 바꾼다. 아직 안 했으면 그 기구에서의 무게로 처방을 바꾸고,
  /// 이미 한 운동이면 기록을 그 기구로 옮긴다(예: 엠토쳐로 적혔지만 실제로는 레전더리로 한 날).
  /// 그 기구로 이 운동을 마지막으로 했을 때 세트별 무게(완료 세트). 같은 운동 기록이 없으면
  /// 같은 동작의 한쪽/양쪽 버전(원암 랫풀다운 ↔ 랫풀다운 '한쪽씩'), 그다음 같은 계열에서 찾는다.
  /// 한쪽씩 하는지 여부가 다르면(무게 기준이 달라) 쓰지 않는다.
  List<double>? lastWeightsOn(String exerciseId, String machine) {
    final ex = exerciseById(exerciseId);
    if (ex == null) return null;
    final side = {exerciseId, ?bothSidesOf(exerciseId)?.id, ?oneSideOf(exerciseId)?.id};
    final fam = familyOf(exerciseId);
    final done = myPlans.where((p) => p.isFinished).toList()..sort((a, b) => b.date.compareTo(a.date));
    for (final tier in [0, 1, 2]) {
      for (final p in done) {
        for (final e in p.exercises) {
          if (e.warmup || e.machine != machine || !e.anyCompleted) continue;
          final ok = switch (tier) {
            0 => e.exerciseId == exerciseId,
            1 => side.contains(e.exerciseId),
            _ => familyOf(e.exerciseId) == fam,
          };
          if (!ok) continue;
          final oneSide = (exerciseById(e.exerciseId)?.unilateral ?? false) || e.oneSide;
          if (oneSide != ex.unilateral) continue;
          final ws = [for (final s in e.sets) if (s.completed && s.effectiveWeight > 0) s.effectiveWeight];
          if (ws.isNotEmpty) return ws;
        }
      }
    }
    return null;
  }

  /// [pe] 처방 무게를 그 기구 지난 기록(세트별)으로 채운다. 기록이 없으면 false.
  bool _applyMachineHistory(DayPlan plan, PlannedExercise pe, String machine) {
    final ex = exerciseById(pe.exerciseId);
    final hist = lastWeightsOn(pe.exerciseId, machine);
    if (ex == null || hist == null || pe.sets.isEmpty) return false;
    final step = stepForPlan(plan)[pe.equipmentType] ?? ex.loadType.increment;
    for (var i = 0; i < pe.sets.length; i++) {
      final s0 = pe.sets[i];
      final w = ex.scaleLoad(hist[min(i, hist.length - 1)], plan.loadFactor);
      pe.sets[i] = SetEntry(targetReps: s0.targetReps, targetWeight: max(step, LoadEstimator.roundTo(w, step)), level: s0.level, extra: s0.extra);
    }
    pe.fresh = null;
    return true;
  }

  Future<void> setMachine(DayPlan plan, PlannedExercise pe, String machine) async {
    final old = pe.machine ?? equipmentFor(plan, pe.equipmentType)?.displayName;
    if (old == machine) {
      // 종류에 기구가 하나뿐이어도 이름을 붙여 둔다(기구별 기록·주로 쓰는 기구 계산용).
      if (pe.machine == null) {
        pe.machine = machine;
        await _save();
      }
      return;
    }
    pe.machine = machine;
    final prog = progress[pe.exerciseId];
    final ex = exerciseById(pe.exerciseId);
    if (pe.anyCompleted || plan.isFinished) {
      if (prog != null && plan.isFinished) {
        final done = pe.sets.where((s) => s.completed).fold<double>(0, (a, s) => max(a, s.effectiveWeight));
        final free = !pe.equipmentType.perMachine;
        if (!free && old != null && prog.lastMachine == old && prog.machineWeights[old] == prog.workingWeight) prog.machineWeights.remove(old);
        if (prog.lastMachine == null || prog.lastMachine == old) {
          // 그 기구에서 실제로 든 무게를 그 기구 기록으로.
          if (!free) prog.machineWeights[machine] = done > 0 ? done : prog.workingWeight;
          prog.lastMachine = machine;
        }
      }
    } else if (ex != null) {
      final w = pe.equipmentType.perMachine ? prog?.machineWeights[machine] : null;
      final top = pe.sets.isEmpty ? 0.0 : pe.topSet.targetWeight;
      if ((w == null || w <= 0) && pe.equipmentType.perMachine) {
        // 이 운동으로 이 기구 기록은 없지만, 실제로 이 기구에서 한 기록(같은 동작 한쪽씩 등)이 있으면 그 무게로.
        _applyMachineHistory(plan, pe, machine);
      } else if (w != null && w > 0 && top > 0) {
        final step = stepForPlan(plan)[pe.equipmentType] ?? ex.loadType.increment;
        final target = ex.scaleLoad(w, plan.loadFactor);
        for (var i = 0; i < pe.sets.length; i++) {
          final s0 = pe.sets[i];
          pe.sets[i] = SetEntry(
            targetReps: s0.targetReps,
            targetWeight: max(step, LoadEstimator.roundTo(s0.targetWeight / top * target, step)),
            level: s0.level,
            extra: s0.extra,
          );
        }
      }
    }
    _markCustom(plan);
    await _save();
  }

  /// 같은 동작을 다른 도구로(고블릿 스쿼트: 케틀벨 ↔ 덤벨). 무게는 새 도구 눈금에 맞춰 반올림.
  Future<void> setEquipmentType(DayPlan plan, PlannedExercise pe, EquipmentType type) async {
    if (pe.equipmentType == type) return;
    final i = plan.exercises.indexOf(pe);
    final ex = exerciseById(pe.exerciseId);
    if (i < 0 || ex == null) return;
    final step = stepForPlan(plan)[type] ?? ex.loadType.increment;
    plan.exercises[i] = pe.copyWith(equipmentType: type, clearMachine: true, sets: [
      for (final s in pe.sets)
        SetEntry(
          targetReps: s.targetReps,
          targetWeight: s.targetWeight > 0 ? max(step, LoadEstimator.roundTo(s.targetWeight, step)) : s.targetWeight,
          level: s.level,
          extra: s.extra,
        ),
    ]);
    _markCustom(plan);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 화면 무게 배율(기구별 '한쪽/양쪽' 기준). 표시 = 내부 × 배율.
  /// 덤벨 하나를 두 손으로 드는 운동(풀오버 등)은 덤벨 1개 무게 그대로.
  /// 합계 기준 원판 머신(하이 로우 등)을 '한쪽씩' 하면 한쪽에만 원판을 끼우므로 합계의 반을 보여준다.
  double weightFactor(DayPlan plan, EquipmentType type, {PlannedExercise? pe}) {
    if (_singleDumbbell(type, pe)) return 1;
    final e = equipmentFor(plan, type, pe: pe);
    if (e == null) return 1;
    return e.displayFactor * (_halfForOneSide(e, pe) ? 0.5 : 1);
  }

  String weightBasisLabel(DayPlan plan, EquipmentType type, {PlannedExercise? pe}) {
    if (_singleDumbbell(type, pe)) return '덤벨 1개';
    final e = equipmentFor(plan, type, pe: pe);
    if (e == null) return '';
    return _halfForOneSide(e, pe) ? '한쪽 ${e.basisLabel}'.trim() : e.basisLabel;
  }

  /// 루틴 밖(인증 카드·통계)에서 무게를 보여 줄 때: 화면 배율과 짧은 꼬리표('한쪽'·'양손 합'·'').
  /// 루틴 화면과 같은 기준이라, 한쪽 기준으로 적은 기구는 어디서나 한쪽 무게로 보인다.
  (double, String) weightView(DayPlan plan, PlannedExercise pe) {
    final type = pe.equipmentType;
    final f = weightFactor(plan, type, pe: pe);
    if (_singleDumbbell(type, pe)) return (f, '');
    final e = equipmentFor(plan, type, pe: pe);
    if (e == null) return (f, '');
    final handDefault = GymEquipment.perSideByDefault(type); // 덤벨·케틀벨은 원래 한 손 기준
    if (_halfForOneSide(e, pe)) return (f, '한쪽');
    if (e.effectiveBasis == 'perSide') return (f, handDefault ? '' : '한쪽');
    return (f, handDefault ? '양손 합' : '');
  }

  static bool _halfForOneSide(GymEquipment e, PlannedExercise? pe) =>
      pe != null && pe.oneSide && e.sledMatters && e.effectiveBasis == 'total';

  static bool _singleDumbbell(EquipmentType type, PlannedExercise? pe) =>
      type == EquipmentType.dumbbell && pe != null && singleDumbbellIds.contains(pe.exerciseId);

  /// 앞으로 할 날의 처방(목표 무게·횟수)을 직접 바꾼다. 그 운동의 모든 세트에 적용.
  /// 처방 바꾸기. [index] 세트를 고른 값으로 하고, 나머지 세트도 같은 만큼 옮긴다([onlyThis]면 그 세트만)
  /// (램프업처럼 세트마다 무게가 다르면 그 간격을 유지).
  Future<void> setTarget(DayPlan plan, PlannedExercise pe, {int index = 0, int? reps, double? weight, int? level, int? speed, bool onlyThis = false}) async {
    final at = index.clamp(0, pe.sets.length - 1);
    final ref = pe.sets[at];
    final dw = weight == null ? 0.0 : weight - ref.targetWeight;
    final dr = reps == null ? 0 : reps - ref.targetReps;
    for (var i = 0; i < pe.sets.length; i++) {
      if (onlyThis && i != at) continue;
      final s0 = pe.sets[i];
      pe.sets[i] = SetEntry(
        targetReps: max(1, s0.targetReps + dr),
        targetWeight: max(0.0, s0.targetWeight + dw),
        level: level ?? s0.level,
        extra: s0.extra,
        speed: speed ?? s0.speed,
      );
    }
    plan.custom = true;
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 회복 시간이 막 지나서 '회복됐나요?' 물어볼 부위(없으면 null).
  RecoveryCheck? get recoveryCheck {
    final u = currentUser;
    if (u == null) return null;
    return pendingRecoveryCheck(myPlans, u);
  }

  /// '회복됐나요?' 답: 그 부위 회복 시간 보정을 조금씩 옮긴다([feel]이 null이면 묻기만 끝냄).
  Future<void> answerRecovery(MuscleGroup g, RecoveryFeel? feel) async {
    final u = currentUser;
    if (u == null) return;
    u.recoveryAsked[g.name] = DateTime.now();
    if (feel != null) {
      final next = ((u.recoveryAdjust[g.name] ?? 1.0) * feel.factor).clamp(0.75, 1.6);
      if ((next - 1.0).abs() < 0.01) {
        u.recoveryAdjust.remove(g.name);
      } else {
        u.recoveryAdjust[g.name] = double.parse(next.toStringAsFixed(3));
      }
    }
    await _save();
  }

  /// 배운 회복 보정을 지운다(기본값과 몸 조건만 쓰기).
  Future<void> resetRecoveryAdjust() async {
    final u = currentUser;
    if (u == null) return;
    u.recoveryAdjust.clear();
    await _save();
  }

  /// 운동 시작 시각을 직접 정한다(늦게 누른 경우).
  Future<void> setWorkoutStart(DayPlan plan, DateTime at) async {
    plan.startedAt = at;
    await _save();
  }

  /// 같은 헬스장 안에 똑같은(종류·이름·방식 같음) 기구가 여러 개 있으면 하나만 남긴다.
  void _dedupeEquipment() {
    for (final g in _data.gyms) {
      final seen = <String>{};
      g.equipment.removeWhere((e) {
        final k = '${e.type.name}|${e.displayName}|${e.mechanism.name}|${e.extraTypes.map((t) => t.name).join(',')}';
        if (seen.contains(k) && !e.hasPhoto) return true;
        seen.add(k);
        return false;
      });
    }
  }

  /// 루틴에 보여줄 기구 이름: 등록 이름(브랜드 모델명·별칭) 또는 종류 이름.
  String equipmentLabelFor(DayPlan plan, EquipmentType type, {PlannedExercise? pe}) {
    if (type == EquipmentType.bodyweight) return '맨몸';
    return equipmentFor(plan, type, pe: pe)?.displayName ?? type.label;
  }

  /// 그 날 운동할 수 있는 기구: 파트너 헬스장이면 그곳 기구, 아니면 그 날 헬스장 기구.
  Set<EquipmentType> availableFor(DayPlan? p) {
    if (p != null && p.atOtherGym) return {EquipmentType.bodyweight, ...p.venueTypes};
    return (p == null ? activeGym : gymOf(p))?.availableTypes ?? {EquipmentType.bodyweight};
  }

  Map<EquipmentType, double> maxForGym(Gym? g) {
    final m = <EquipmentType, double>{};
    for (final e in g?.equipment ?? const <GymEquipment>[]) {
      if (e.maxWeightKg != null) {
        // 최대 무게는 화면 기준(한쪽 기준 기구면 한쪽)으로 적으니 앱 내부(합계) 기준으로 바꾼다.
        final mx = e.maxWeightKg! / e.displayFactor;
        for (final t in e.allTypes) {
          m[t] = max(m[t] ?? 0, mx);
        }
      }
    }
    _fillImplied(g, m, (e) => e.maxWeightKg == null ? null : e.maxWeightKg! / e.displayFactor);
    return m;
  }

  Map<EquipmentType, double> stepForGym(Gym? g) {
    final m = <EquipmentType, double>{};
    final sex = currentUser?.sex ?? Sex.male;
    for (final e in g?.equipment ?? const <GymEquipment>[]) {
      final st = e.effectiveStepFor(sex) / e.displayFactor; // 한쪽 5kg 스택 2개 → 합계 10kg씩
      if (st > 0) {
        for (final t in e.allTypes) {
          m[t] = st;
        }
      }
    }
    _fillImplied(g, m, (e) {
      final st = e.effectiveStepFor(sex) / e.displayFactor;
      return st > 0 ? st : null;
    });
    // 헬스장에 따로 안 적힌 바벨류도 원판 기준 한 칸으로.
    final bar = sex == Sex.female ? 5.0 : 10.0;
    for (final t in const [EquipmentType.barbell, EquipmentType.ezBar, EquipmentType.trapBar, EquipmentType.safetySquatBar, EquipmentType.smithMachine]) {
      m.putIfAbsent(t, () => bar);
    }
    return m;
  }

  /// 전용 기구가 없는 종류는 그 역할을 하는 기구(멀티스테이션 등)의 값으로 채운다.
  void _fillImplied(Gym? g, Map<EquipmentType, double> m, double? Function(GymEquipment) value) {
    for (final e in g?.equipment ?? const <GymEquipment>[]) {
      final v = value(e);
      if (v == null) continue;
      for (final sub in e.impliedTypes) {
        m.putIfAbsent(sub, () => v);
      }
    }
  }

  Map<EquipmentType, double> maxForPlan(DayPlan? p) => p != null && p.atOtherGym
      ? maxForGym(Gym(id: '_venue', name: p.venueName ?? '', equipment: p.venueEquipment))
      : maxForGym(p == null ? activeGym : gymOf(p));
  Map<EquipmentType, double> stepForPlan(DayPlan? p) => p != null && p.atOtherGym
      ? stepForGym(Gym(id: '_venue', name: p.venueName ?? '', equipment: p.venueEquipment))
      : stepForGym(p == null ? activeGym : gymOf(p));

  /// 계획을 새로 만들 때 이전 계획의 장소(헬스장·파트너 헬스장)를 그대로 옮긴다.
  void _copyVenue(DayPlan from, DayPlan to) {
    to.gymId = from.gymId;
    to.gymConfirmed = from.gymConfirmed;
    to.venueOwner = from.venueOwner;
    to.venueGymId = from.venueGymId;
    to.venueName = from.venueName;
    to.venueTypes = List.of(from.venueTypes);
    to.venueEquipment = List.of(from.venueEquipment);
  }

  /// 파트너에게 보낼 장소 정보.
  SharedVenue? venueOf(DayPlan p) {
    if (p.venueOwner == null || p.venueGymId == null) return null;
    return SharedVenue(
      owner: p.venueOwner!,
      gymId: p.venueGymId!,
      name: p.venueName ?? '',
      types: p.atOtherGym ? p.venueTypes : (gymById(p.venueGymId)?.availableTypes.toList() ?? const []),
      equipment: p.atOtherGym ? p.venueEquipment : (gymById(p.venueGymId)?.equipment ?? const []),
    );
  }

  /// 장소를 계획에 적용(내 헬스장이면 gymId, 파트너 헬스장이면 그 기구 목록).
  /// 그 날 가기로 한 내 헬스장 id(날짜별 지정, 또는 내 헬스장에서 하는 파트너 장소).
  String? _ownGymIdOf(DayPlan p) {
    if (p.gymId != null && gymById(p.gymId) != null) return p.gymId;
    final myUid = cloudSignedIn ? CloudSync.instance.user!.uid : null;
    if (p.venueOwner != null && p.venueOwner == myUid && gymById(p.venueGymId) != null) return p.venueGymId;
    return null;
  }

  void _applyVenue(DayPlan plan, SharedVenue v) {
    final myUid = cloudSignedIn ? CloudSync.instance.user!.uid : null;
    plan.venueOwner = v.owner;
    plan.venueGymId = v.gymId;
    plan.venueName = v.name;
    if (v.owner == myUid && gymById(v.gymId) != null) {
      plan.gymId = v.gymId;
      plan.venueTypes = [];
      plan.venueEquipment = [];
    } else {
      plan.venueTypes = List.of(v.types);
      plan.venueEquipment = List.of(v.equipment);
    }
  }

  /// 당일에 '오늘 어디서?'를 물어야 하는지: 헬스장이 둘 이상이고, 미리 짠 루틴을 아직 시작 안 했을 때.
  /// 그 날 운동할 헬스장이 정해졌나(직접 골랐거나, 헬스장이 하나뿐이거나, 남의 헬스장·파트너 운동).
  bool gymDecided(DayPlan plan) =>
      plan.gymConfirmed || _data.gyms.length < 2 || plan.atOtherGym || plan.partnerName != null;

  bool needsGymPick(DayPlan plan) =>
      _data.gyms.length >= 2 &&
      !plan.gymConfirmed &&
      !plan.isRest &&
      !plan.isFinished &&
      plan.partnerName == null &&
      !plan.atOtherGym &&
      plan.exercises.isNotEmpty &&
      !plan.exercises.any((e) => e.anyCompleted);

  MuscleGroup _groupOf(PlannedExercise pe) =>
      exerciseById(pe.exerciseId)?.loadType == LoadType.cardio ? MuscleGroup.cardio : pe.effectiveGroup;

  List<MuscleGroup> _groupOrder(DayPlan plan) {
    final out = <MuscleGroup>[];
    for (final pe in plan.exercises) {
      if (pe.warmup) continue;
      final g = _groupOf(pe);
      if (!out.contains(g)) out.add(g);
    }
    return out;
  }

  /// 본운동을 [order] 부위 순서로(같은 부위 안 순서는 유지). 워밍업은 앞 그대로.
  void _applyGroupOrder(DayPlan plan, List<MuscleGroup> order) {
    if (order.length < 2) return;
    int rank(PlannedExercise pe) {
      final i = order.indexOf(_groupOf(pe));
      return i < 0 ? order.length : i;
    }
    final warm = [for (final e in plan.exercises) if (e.warmup) e];
    final main = [for (final e in plan.exercises) if (!e.warmup) e];
    final idx = {for (var i = 0; i < main.length; i++) main[i]: i};
    main.sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
    });
    plan.exercises
      ..clear()
      ..addAll([...warm, ...main]);
  }

  /// 오늘 갈 헬스장을 골랐다. 짜인 헬스장과 같으면 그대로, 다르면 그 헬스장 기구로 같은 부위를 다시 짠다.
  Future<void> pickDayGym(DayPlan plan, String gymId) async {
    if ((gymOf(plan)?.id ?? activeGym?.id) == gymId) {
      plan.gymId = gymId;
      plan.gymConfirmed = true;
      await _save();
      return;
    }
    // 직접 정한 부위 순서(가슴 → 등 …)는 새로 짜도 그대로.
    final order = _groupOrder(plan);
    await rebuildDayAtGym(plan, gymId);
    final p = planOn(plan.date);
    if (p != null) {
      p.gymConfirmed = true;
      _applyGroupOrder(p, order);
      await _save();
    }
  }

  /// 다른 헬스장으로 바꾸고, 같은 부위로 그 헬스장 기구에 맞춰 루틴을 새로 짠다
  /// (그 헬스장에만 있는 머신도 후보가 된다). 파트너 날이면 파트너에게도 다시 보낸다.
  Future<void> rebuildDayAtGym(DayPlan plan, String gymId) async {
    final gym = gymById(gymId);
    if (gym == null || plan.isFinished) return;
    plan.gymId = gymId;
    plan.gymConfirmed = true;
    if (plan.partnerName != null && cloudSignedIn) {
      plan.venueOwner = CloudSync.instance.user!.uid;
      plan.venueGymId = gymId;
      plan.venueName = gym.name;
    } else {
      plan.venueOwner = null;
      plan.venueGymId = null;
      plan.venueName = null;
    }
    plan.venueTypes = [];
    final base = (plan.title ?? '').split(' · ').first.replaceAll(' ✨', '');
    // changeDayFocus가 파트너 날이면 파트너에게도 다시 보낸다.
    // 자동으로 짠 날은 자동 유산소도 그대로, 부위를 직접 고른 날은 고른 대로.
    await changeDayFocus(plan.date, List.of(plan.focus), title: base.isEmpty ? null : base, shiftFollowing: false, keepAutoCardio: !plan.custom);
  }

  /// 다른 헬스장으로 바꾸고, 거기 없는 기구의 운동을 비슷한 운동으로 대체한다.
  /// 운동 구성(세트 수·횟수 틀)은 최대한 유지. 바뀐 내용을 문장으로 돌려준다.
  Future<List<String>> switchDayGym(DayPlan plan, String gymId) async {
    _markCustom(plan);
    final u = currentUser;
    final gym = _data.gyms.where((g) => g.id == gymId).firstOrNull;
    if (u == null || gym == null || plan.isFinished) return const [];
    plan.gymConfirmed = true;
    final avail = gym.availableTypes;
    final msgs = <String>[];
    final used = plan.exercises.map((e) => e.exerciseId).toSet();
    for (var i = 0; i < plan.exercises.length; i++) {
      final pe = plan.exercises[i];
      final ex = exerciseById(pe.exerciseId);
      if (ex == null) continue;
      if (ex.canDoWith(avail)) {
        if (!avail.contains(pe.equipmentType)) {
          final eq = ex.pickEquipment(avail);
          plan.exercises[i] = PlannedExercise(
            exerciseId: pe.exerciseId,
            equipmentType: eq,
            restSeconds: pe.restSeconds,
            sets: pe.sets,
            note: '${gym.name}: ${pe.equipmentType.label} 대신 ${eq.label}',
            personal: pe.personal,
            cardio: pe.cardio,
          )
            ..gearPct = pe.gearPct
            ..superset = pe.superset;
          msgs.add('${ex.name}: ${pe.equipmentType.label} → ${eq.label}');
        }
        continue;
      }
      final alt = substituteFor(ex, avail, exclude: used);
      if (alt == null) {
        msgs.add('${ex.name}: ${gym.name}에 할 수 있는 기구가 없어 제외');
        plan.exercises.removeAt(i);
        i--;
        continue;
      }
      used.add(alt.id);
      final base = _planSingle(alt, u);
      final eq = alt.pickEquipment(avail);
      plan.exercises[i] = PlannedExercise(
        exerciseId: alt.id,
        equipmentType: eq,
        restSeconds: pe.restSeconds,
        sets: List.generate(
          pe.sets.length,
          (k) {
            final s = base.sets[min(k, base.sets.length - 1)];
            return SetEntry(targetReps: s.targetReps, targetWeight: s.targetWeight, level: s.level);
          },
        ),
        note: '${gym.name}에 ${pe.equipmentType.label} 없음 → ${ex.name} 대체',
        personal: pe.personal,
      )
        ..gearPct = base.gearPct
        ..superset = pe.superset;
      msgs.add('${ex.name} → ${alt.name} (${eq.label})');
    }
    plan.gymId = gymId;
    if (plan.partnerName != null && cloudSignedIn) {
      plan.venueOwner = CloudSync.instance.user!.uid;
      plan.venueGymId = gymId;
      plan.venueName = gym.name;
    } else {
      plan.venueOwner = null;
      plan.venueGymId = null;
      plan.venueName = null;
    }
    plan.venueTypes = [];
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
    return msgs;
  }

  Map<EquipmentType, double> get equipmentMax => maxForGym(activeGym);

  /// 기구 종류별 무게 한 칸(핀 5 / 원판 2.5 / 사용자 지정).
  Map<EquipmentType, double> get equipmentStep => stepForGym(activeGym);

  Map<String, ExerciseProgress> get progress =>
      _data.progress.putIfAbsent(currentUser?.id ?? '_', () => {});

  /// 앱을 연 뒤 클라우드에서 최신 기록을 한 번 받아왔는지(받기 전엔 자동 처리를 하지 않는다).
  bool _initialSyncDone = false;

  Future<void> load() async {
    _data = await _store.load();
    _registerCustomMoves();
    _backfillMachineUses();
    _cleanSupersets();
    // 이미 만들어 둔 루틴도: 가슴 날의 풀오버처럼 두 부위 운동은 그 날 부위로.
    for (final p in _data.plans) {
      if (!p.isFinished && !p.isRest) SessionGenerator.assignAltGroups(p.exercises, p.focus);
    }
    // 중복 정리를 먼저 해야, 정리된 걸 '내가 고친 것'으로 잡아 친구에게 수정 알림이 가지 않는다.
    _dedupeEquipment();
    _snapshotEntities();
    final loadedAt = _data.updatedAt;
    _loaded = true;
    _awakenCatchUp();
    if (!cloudSignedIn) _initialSyncDone = true;
    if (cloudSignedIn) {
      // 계정 세션이 살아 있으면 로그인 화면을 건너뛴다.
      _ensureProfileForAccount();
      _authed = currentUser != null;
      notifyListeners();
      // 다른 기기에서 바꾼 내용이 있으면 내려받는다 (실패해도 로컬로 계속).
      var pulled = false;
      try {
        await _pullIfNewer(baseline: loadedAt);
        _ensureProfileForAccount();
        _authed = currentUser != null;
        pulled = true;
      } catch (_) {}
      if (pulled) {
        _initialSyncDone = true;
        if (_pendingPush || _data.unsynced) _pushDebounce(_pushNow);
        _pendingPush = false;
        await _autoBackupDaily();
      } else {
        // 오프라인: 올리지 않고 이 기기에서만 쓴다. 다음 동기화 때 합친다.
        _initialSyncDone = true;
      }
      await refreshInbox();
      await catchUpMissed();
      try {
        await _publishPublic();
      } catch (_) {}
      unawaited(_supaOnStart());
    }
    notifyListeners();
  }

  /// 계정으로 들어왔는데 프로필이 없으면 계정 이름으로 하나 만든다.
  void _ensureProfileForAccount() {
    if (!cloudSignedIn) return;
    if (_data.profiles.isEmpty) {
      final name = CloudSync.instance.displayName?.trim();
      final email = CloudSync.instance.email ?? '';
      final p = UserProfile(
        id: newId(),
        name: (name == null || name.isEmpty) ? email.split('@').first : name,
        onboarded: false,
      );
      if (_data.gyms.isNotEmpty) p.activeGymId = _data.gyms.first.id;
      _data.profiles.add(p);
      _data.currentUserId = p.id;
    } else if (currentUser == null) {
      _data.currentUserId = _data.profiles.first.id;
    }
  }

  /// 워밍업에서 실제로 든 무게(체크한 세트)를 운동별로 기억하고,
  /// 아직 시작 안 한 오늘·앞날 워밍업도 그 무게로 맞춘다.
  /// 헬스장 기구에 붙은 직접 등록 운동을 운동 목록에 올린다.
  void _registerCustomMoves() {
    setCustomExercises([
      for (final g in _data.gyms)
        for (final e in g.equipment)
          if (e.move != null) customExercise(e),
    ]);
  }

  /// 기구에 직접 등록한 운동을 붙이거나(바꾸거나) 뗀다.
  Future<void> setEquipmentMove(String gymId, String equipmentId, CustomMove? move) async {
    final e = gymById(gymId)?.equipment.where((e) => e.id == equipmentId).firstOrNull;
    if (e == null) return;
    e.move = move;
    await _save();
  }

  /// 운동 중인 오늘 루틴: 이미 체크한 운동들 때문에 지친 만큼, 아직 시작 안 한 운동 무게를 덜어 둔다.
  /// 체크를 풀면 다시 원래 무게로. 사용자가 무게를 직접 고친 운동은 건드리지 않는다.
  void _applyFatigue() {
    for (final plan in myPlans) {
      if (dateOnly(plan.date) != dateOnly(today) || plan.isFinished || plan.partnerName != null) continue;
      final done = <(Exercise, int)>[
        for (final e in plan.exercises)
          if (!e.warmup && !e.skipMine && e.anyCompleted)
            if (exerciseById(e.exerciseId) case final x?) (x, e.sets.where((s) => s.completed).length),
      ];
      final steps = stepForPlan(plan);
      for (final pe in plan.exercises) {
        if (pe.warmup || pe.anyCompleted || pe.fatiguePct < 0) continue;
        final ex = exerciseById(pe.exerciseId);
        if (ex == null || pe.sets.every((s) => s.targetWeight <= 0)) continue;
        final step = steps[pe.equipmentType] ?? ex.loadType.increment;
        double at(double w, int pct) =>
            pct == 0 ? w : max(step, LoadEstimator.roundTo(w * (ex.assisted ? 100 + pct : 100 - pct) / 100, step));
        // 앞서 덜어 둔 무게가 그대로인지(다른 곳에서 무게를 고쳤으면 손 뗀다).
        final fresh = pe.fresh;
        if (fresh != null) {
          final same = fresh.length == pe.sets.length &&
              [for (var i = 0; i < fresh.length; i++) (at(fresh[i], pe.fatiguePct) - pe.sets[i].targetWeight).abs() < 0.01].every((b) => b);
          if (!same) {
            pe.fresh = null;
            pe.fatiguePct = -1;
            continue;
          }
        }
        final pct = Fatigue.percent(ex, done);
        if (pct == pe.fatiguePct) continue;
        final base = fresh ?? [for (final s in pe.sets) s.targetWeight];
        for (var i = 0; i < pe.sets.length; i++) {
          final s = pe.sets[i];
          pe.sets[i] = SetEntry(
            targetReps: s.targetReps,
            targetWeight: s.targetWeight <= 0 ? s.targetWeight : at(base[i], pct),
            doneReps: s.doneReps,
            doneWeight: s.doneWeight,
            completed: s.completed,
            level: s.level,
            doneLevel: s.doneLevel,
            extra: s.extra,
            speed: s.speed,
            doneSpeed: s.doneSpeed,
          );
        }
        pe.fatiguePct = pct;
        pe.fresh = pct == 0 ? null : base;
      }
    }
  }

  /// 운동별로 지난번에 한쪽씩 했는지 기억하고, 바뀌었으면 아직 시작 안 한 오늘·앞날 그 운동도 맞춘다.
  void _learnOneSide() {
    final plans = [...myPlans]..sort((a, b) => a.date.compareTo(b.date));
    final last = <String, bool>{};
    for (final p in plans) {
      for (final e in p.exercises) {
        if (!e.warmup && e.anyCompleted) last[e.exerciseId] = e.oneSide;
      }
    }
    final changed = <String, bool>{};
    for (final e in last.entries) {
      final pr = progress[e.key];
      if (pr == null || pr.lastOneSide == e.value) continue;
      pr.lastOneSide = e.value;
      changed[e.key] = e.value;
    }
    if (changed.isEmpty) return;
    for (final p in plans) {
      if (p.date.isBefore(today) || p.isFinished || p.isStarted) continue;
      for (final e in p.exercises) {
        final v = changed[e.exerciseId];
        final ex = exerciseById(e.exerciseId);
        if (v == null || e.warmup || e.anyCompleted || ex == null || !canDoOneSide(ex)) continue;
        e.oneSide = v;
      }
    }
  }

  /// 워밍업 운동을 본 운동 무게(평소 작업 무게의 80% 이상)로 했으면 본세트로 옮긴다.
  /// 워밍업 무게로 학습되지 않고, 앞 운동 피로·진행 계산에도 바로 들어간다.
  /// 운동 중에는 슈퍼세트로 묶인 워밍업은 그대로 둔다(하다가 순서·묶음이 풀리지 않게).
  /// 그런 건 운동을 끝낼 때([only]) 옮긴다.
  void _promoteWarmups({DayPlan? only}) {
    final u = currentUser;
    if (u == null) return;
    for (final plan in only != null ? [only] : myPlans) {
      if (plan.isFinished || plan.partnerName != null || dateOnly(plan.date).isAfter(dateOnly(today))) continue;
      for (var i = 0; i < plan.exercises.length; i++) {
        final pe = plan.exercises[i];
        if (!pe.warmup || stretchIds.contains(pe.exerciseId)) continue;
        if (only == null && pe.superset != null) continue;
        final ex = exerciseById(pe.exerciseId);
        if (ex == null || ex.assisted || ex.loadType == LoadType.cardio || ex.loadType == LoadType.bodyweight) continue;
        final done = [for (final s in pe.sets) if (s.completed && s.effectiveWeight > 0) s.effectiveWeight];
        if (done.isEmpty) continue;
        final work = _planSingle(ex, u, plan, pe.equipmentType).topSet.targetWeight;
        if (work <= 0 || done.reduce(max) < work * 0.8) continue;
        final main = PlannedExercise(
          exerciseId: pe.exerciseId,
          equipmentType: pe.equipmentType,
          restSeconds: max(pe.restSeconds, 60),
          sets: pe.sets,
          note: '워밍업에서 본세트로 옮김',
          personal: pe.personal,
          groupOverride: pe.groupOverride,
          oneSide: pe.oneSide,
          machine: pe.machine,
        )
          ..grip = pe.grip
          ..fatiguePct = -1;
        plan.exercises.removeAt(i);
        // 같은 구역 본 운동 맨 앞에(이미 한 운동이라 순서상 먼저).
        final sec = SessionGenerator.sectionOf(main);
        var at = plan.exercises.indexWhere((e) => !e.warmup && SessionGenerator.sectionOf(e) == sec);
        if (at < 0) at = plan.exercises.lastIndexWhere((e) => e.warmup) + 1;
        plan.exercises.insert(at, main);
        plan.custom = true;
        i--;
      }
    }
  }

  /// 워밍업 끄기: 워밍업으로 잡힌 운동을 본 운동으로 바꾼다. 아직 안 했으면 본 운동 무게·세트로 다시 처방.
  /// 본 운동 → 워밍업(가볍게 2세트, 워밍업 구역 맨 뒤로). 이미 한 세트가 있으면 바꾸지 않는다.
  Future<void> makeWarmup(DayPlan plan, PlannedExercise pe) async {
    final u = currentUser;
    final ex = exerciseById(pe.exerciseId);
    final i = plan.exercises.indexOf(pe);
    if (u == null || ex == null || i < 0 || pe.warmup || pe.anyCompleted || plan.isFinished) return;
    final gen = SessionGenerator(SessionRequest(
      groups: [ex.group],
      available: {...availableFor(plan), pe.equipmentType},
      progress: progress,
      profile: u,
      minutesBudget: 120,
      equipmentMax: maxForPlan(plan),
      equipmentStep: stepForPlan(plan),
      machines: machinesForPlan(plan),
      machineLastUsed: machineLastUsed,
    ));
    final w = gen.planWarmup(ex);
    final warm = PlannedExercise(
      exerciseId: pe.exerciseId,
      equipmentType: pe.equipmentType,
      restSeconds: w.restSeconds,
      sets: w.sets,
      note: '본 운동에서 워밍업으로',
      warmup: true,
      personal: pe.personal,
      groupOverride: pe.groupOverride,
      oneSide: pe.oneSide,
      machine: pe.machine,
    )..grip = pe.grip;
    // 슈퍼세트 짝이 있었으면 풀린다(본 운동과 워밍업은 묶지 않는다).
    plan.exercises.removeAt(i);
    final at = plan.exercises.lastIndexWhere((e) => e.warmup) + 1;
    plan.exercises.insert(at, warm);
    _cleanSupersets();
    _markCustom(plan);
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
  }

  Future<void> makeMain(DayPlan plan, PlannedExercise pe) async {
    final u = currentUser;
    final ex = exerciseById(pe.exerciseId);
    final i = plan.exercises.indexOf(pe);
    if (u == null || ex == null || i < 0 || !pe.warmup) return;
    final base = pe.anyCompleted ? null : _planSingle(ex, u, plan, pe.equipmentType);
    final main = PlannedExercise(
      exerciseId: pe.exerciseId,
      equipmentType: pe.equipmentType,
      restSeconds: base?.restSeconds ?? max(pe.restSeconds, 60),
      sets: base?.sets ?? pe.sets,
      note: '워밍업에서 본 운동으로',
      personal: pe.personal,
      groupOverride: pe.groupOverride,
      oneSide: pe.oneSide,
      machine: pe.machine ?? base?.machine,
    )
      ..grip = pe.grip
      ..gearPct = base?.gearPct ?? 0
      ..fatiguePct = pe.anyCompleted ? -1 : 0;
    if (base != null && pe.machine != null) _applyMachineHistory(plan, main, pe.machine!);
    plan.exercises.removeAt(i);
    // 같은 구역 본 운동 맨 뒤에.
    final sec = SessionGenerator.sectionOf(main);
    var at = plan.exercises.lastIndexWhere((e) => !e.warmup && SessionGenerator.sectionOf(e) == sec) + 1;
    if (at <= 0) at = plan.exercises.lastIndexWhere((e) => e.warmup) + 1;
    plan.exercises.insert(at, main);
    _markCustom(plan);
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
  }

  void _learnWarmups() {
    final u = currentUser;
    if (u == null) return;
    final plans = [...myPlans]..sort((a, b) => a.date.compareTo(b.date));
    final learned = <String, double>{};
    for (final p in plans) {
      for (final e in p.exercises) {
        // 슈퍼세트 워밍업은 끝낼 때 본세트로 옮길지 정하니 그때 배운다.
        if (!e.warmup || (e.superset != null && !p.isFinished)) continue;
        final done = [for (final s in e.sets) if (s.completed && s.effectiveWeight > 0) s.effectiveWeight];
        if (done.isNotEmpty) learned[e.exerciseId] = done.reduce(max);
      }
    }
    var changed = false;
    for (final e in learned.entries) {
      if (u.warmupWeights[e.key] != e.value) {
        u.warmupWeights[e.key] = e.value;
        changed = true;
      }
    }
    if (!changed) return;
    for (final p in plans) {
      if (p.date.isBefore(today) || p.isFinished) continue;
      for (final e in p.exercises) {
        final w = learned[e.exerciseId];
        if (!e.warmup || w == null || e.anyCompleted) continue;
        for (var i = 0; i < e.sets.length; i++) {
          final s = e.sets[i];
          if (s.targetWeight > 0 && s.targetWeight != w) e.sets[i] = SetEntry(targetReps: s.targetReps, targetWeight: w, extra: s.extra);
        }
      }
    }
  }

  Future<void> _save() async {
    _registerCustomMoves();
    _cleanSupersets();
    _promoteWarmups();
    _learnWarmups();
    _learnOneSide();
    _syncGear();
    _applyFatigue();
    _awakenCatchUp();
    _applyFixedSets();
    _syncAllAlcohol();
    _data.updatedAt = DateTime.now();
    if (cloudSignedIn) _data.unsynced = true;
    _trackEdits();
    await _store.save(_data);
    notifyListeners();
    // 앱을 연 뒤 클라우드 최신본을 받기 전에는 올리지 않는다(옛 데이터로 덮어쓰지 않게).
    if (cloudSignedIn) {
      if (_initialSyncDone) {
        _pushDebounce(_pushNow);
        _supaDebounce(_supaPush);
      } else {
        _pendingPush = true;
      }
    }
  }

  // ───────── Supabase(Postgres) 이중 쓰기 ─────────

  final _supaDebounce = Debouncer(const Duration(seconds: 3));

  /// 마지막으로 올린 행의 내용 해시('plan:id' 등 → 해시). 바뀐 것만 다시 올린다.
  final Map<String, String> _supaHashes = {};
  bool _supaBusy = false;
  DateTime? supaLastPushAt;
  String? supaError;
  bool get supaEnabled => SupaSync.enabled && cloudSignedIn;

  String? get _supaUid => cloudSignedIn ? CloudSync.instance.user?.uid : null;

  /// 바뀐 행만 Postgres 에 올린다. 처음(해시 없음)엔 전부 올라가므로 첫 이전도 이걸로 된다.
  Future<void> _supaPush({bool all = false}) async {
    final uid = _supaUid;
    final u = currentUser;
    if (!SupaSync.enabled || uid == null || u == null || _supaBusy) return;
    _supaBusy = true;
    try {
      final b = RowBundle.fromData(_data, uid, userId: u.id);
      String planOf(Map<String, dynamic> r) => (r['plan_exercise_id'] as String).split(':').first;
      final peByPlan = <String, List<Map<String, dynamic>>>{};
      for (final e in b.planExercises) {
        peByPlan.putIfAbsent(e['plan_id'] as String, () => []).add(e);
      }
      final setsByPlan = <String, List<Map<String, dynamic>>>{};
      for (final s in b.sets) {
        setsByPlan.putIfAbsent(planOf(s), () => []).add(s);
      }
      final cardioByPlan = <String, List<Map<String, dynamic>>>{};
      for (final c in b.cardio) {
        cardioByPlan.putIfAbsent(planOf(c), () => []).add(c);
      }
      final changedPlans = <Map<String, dynamic>>[];
      final newHashes = <String, String>{};
      for (final p in b.plans) {
        final id = p['id'] as String;
        final h = contentHash([p, peByPlan[id] ?? const [], setsByPlan[id] ?? const [], cardioByPlan[id] ?? const []]);
        newHashes['plan:$id'] = h;
        if (all || _supaHashes['plan:$id'] != h) changedPlans.add(p);
      }
      final changedIds = {for (final p in changedPlans) p['id'] as String};
      final userH = b.user == null ? null : contentHash(b.user!);
      final gymsH = contentHash([b.gyms, b.equipment]);
      final progH = contentHash(b.progress);
      final partH = contentHash(b.partners);
      if (userH != null) newHashes['user'] = userH;
      newHashes['gyms'] = gymsH;
      newHashes['progress'] = progH;
      newHashes['partners'] = partH;
      final sendUser = userH != null && (all || _supaHashes['user'] != userH);
      final sendGyms = all || _supaHashes['gyms'] != gymsH;
      final sendProg = all || _supaHashes['progress'] != progH;
      final sendPart = all || _supaHashes['partners'] != partH;
      if (changedPlans.isNotEmpty || sendUser || sendGyms || sendProg || sendPart) {
        await SupaSync.instance.push(RowBundle(
          user: sendUser ? b.user : null,
          gyms: sendGyms ? b.gyms : const [],
          equipment: sendGyms ? b.equipment : const [],
          plans: changedPlans,
          planExercises: [for (final e in b.planExercises) if (changedIds.contains(e['plan_id'])) e],
          sets: [for (final s in b.sets) if (changedIds.contains(planOf(s))) s],
          cardio: [for (final c in b.cardio) if (changedIds.contains(planOf(c))) c],
          progress: sendProg ? b.progress : const [],
          partners: sendPart ? b.partners : const [],
        ));
        // 로컬에서 지운 날짜는 소프트 삭제
        final deletedDates = [
          for (final k in _data.deleted.keys)
            if (k.startsWith('${u.id}|')) k.split('|').last,
        ];
        if (deletedDates.isNotEmpty) await SupaSync.instance.softDeletePlans(uid, deletedDates);
        _supaHashes
          ..clear()
          ..addAll(newHashes);
        supaLastPushAt = DateTime.now();
      }
      supaError = null;
    } catch (e) {
      supaError = e.toString();
    } finally {
      _supaBusy = false;
      notifyListeners();
    }
  }

  /// 로그인·앱 시작 시: Postgres 에 아직 데이터가 없으면 전부 올린다(첫 이전).
  /// [supabasePrimary] 면 계획을 Postgres 에서 읽어 로컬과 합친다(더 진행된 쪽을 남김).
  Future<void> _supaOnStart() async {
    final uid = _supaUid;
    final u = currentUser;
    if (!SupaSync.enabled || uid == null || u == null) return;
    try {
      final has = await SupaSync.instance.hasUser(uid);
      if (!has) {
        await _supaPush(all: true);
        return;
      }
      if (supabasePrimary) {
        final snap = await SupaSync.instance.pull(uid, localUserId: u.id);
        var changed = 0;
        for (final rp in snap.plans) {
          final i = _data.plans.indexWhere((p) => p.userId == u.id && dateKey(p.date) == dateKey(rp.date));
          if (i < 0) {
            _data.plans.add(rp);
            changed++;
          } else if (_rankWith(rp, _data.deleted) > _rankWith(_data.plans[i], _data.deleted)) {
            _data.plans[i] = rp;
            changed++;
          }
        }
        if (changed > 0) {
          await _store.save(_data);
          notifyListeners();
        }
      }
      await _supaPush();
    } catch (e) {
      supaError = e.toString();
      notifyListeners();
    }
  }

  bool _pendingPush = false;

  /// 마지막으로 본 헬스장·프로필 내용('gym:id' → json). 바뀐 것만 수정 시각을 찍는다.
  final Map<String, String> _entityJson = {};

  Map<String, String> _entities(AppData d) => {
        for (final g in d.gyms) 'gym:${g.id}': jsonEncode(g.toJson()),
        for (final p in d.profiles) 'profile:${p.id}': jsonEncode(p.toJson()),
      };

  void _snapshotEntities() {
    _entityJson
      ..clear()
      ..addAll(_entities(_data));
    _equipSig
      ..clear()
      ..addAll({for (final g in _data.gyms) g.id: g.equipSignature});
  }

  /// 헬스장별 기구 내용 서명. 내가 기구를 고치면(동기화로 받은 게 아니라) 기구 수정 시각을 찍는다.
  final Map<String, String> _equipSig = {};

  void _trackEdits() {
    final now = DateTime.now();
    for (final g in _data.gyms) {
      final sig = g.equipSignature;
      final before = _equipSig[g.id];
      if (before != null && before != sig) g.equipEditedAt = now;
      _equipSig[g.id] = sig;
    }
    final cur = _entities(_data);
    for (final e in cur.entries) {
      if (_entityJson[e.key] != e.value) _data.editedAt[e.key] = now;
    }
    for (final k in _entityJson.keys) {
      if (!cur.containsKey(k)) _data.deleted[k] = now;
    }
    _entityJson
      ..clear()
      ..addAll(cur);
  }

  /// 헬스장·프로필을 하나씩 비교해 더 최근에 고친 쪽을 [into]에 남긴다. 바뀐 수.
  /// (지운 표시 합치기는 [_keepRecordedPlans]가 먼저 한다)
  int _mergeEntities({required AppData from, required AppData into}) {
    var n = 0;
    final intoEdits = Map.of(into.editedAt);
    void mergeList<T>(List<T> src, List<T> dst, String prefix, String Function(T) id) {
      for (final x in src) {
        final key = '$prefix:${id(x)}';
        final fe = from.editedAt[key];
        final i = dst.indexWhere((y) => id(y) == id(x));
        if (i < 0) {
          final del = into.deleted[key];
          // 저장된 적 없는 임시 프로필(로그인 직후 자동 생성)은 옮기지 않는다.
          if (prefix == 'profile' && fe == null && into.profiles.isNotEmpty) continue;
          if (del == null || (fe != null && fe.isAfter(del))) {
            dst.add(x);
            n++;
          }
        } else {
          final ie = intoEdits[key];
          if (fe != null && (ie == null || fe.isAfter(ie))) {
            dst[i] = x;
            n++;
          }
        }
      }
    }

    mergeList<Gym>(from.gyms, into.gyms, 'gym', (g) => g.id);
    mergeList<UserProfile>(from.profiles, into.profiles, 'profile', (p) => p.id);
    for (final e in from.editedAt.entries) {
      final cur = into.editedAt[e.key];
      if (cur == null || e.value.isAfter(cur)) into.editedAt[e.key] = e.value;
    }
    bool gone(String key) {
      final del = into.deleted[key];
      final ed = into.editedAt[key];
      return del != null && (ed == null || del.isAfter(ed));
    }
    final before = into.gyms.length + into.profiles.length;
    into.gyms.removeWhere((g) => gone('gym:${g.id}'));
    into.profiles.removeWhere((p) => gone('profile:${p.id}') && p.id != into.currentUserId);
    n += before - into.gyms.length - into.profiles.length;
    return n;
  }

  /// 기록(운동한 날)·헬스장·프로필을 안전하게 합친다. 바뀐 수.
  @visibleForTesting
  int mergeForTest(AppData from, AppData into) => _mergeSafe(from: from, into: into);

  int _mergeSafe({required AppData from, required AppData into}) =>
      _keepRecordedPlans(from: from, into: into) + _mergeEntities(from: from, into: into);


  // ───────── 계정 / 클라우드 동기화 ─────────

  final _pushDebounce = Debouncer(const Duration(seconds: 1));
  String? syncError;
  DateTime? lastSyncedAt;
  bool syncing = false;

  bool get cloudAvailable => CloudSync.isConfigured;
  bool get cloudSignedIn => cloudAvailable && CloudSync.instance.signedIn;
  String? get cloudEmail => cloudAvailable ? CloudSync.instance.email : null;

  /// 이 기기 데이터 일부를 못 읽었을 때(옛 버전 앱 등): 덮어쓰면 그 부분이 사라지므로 올리지 않는다.
  static const _updateNeeded = '이 앱 버전이 모르는 데이터가 있어 클라우드에 올리지 않았어요. 앱을 최신 버전으로 업데이트하세요.';

  Future<void> _pushNow() async {
    if (_data.skippedItems > 0) {
      syncError = _updateNeeded;
      notifyListeners();
      return;
    }
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      // 1) 클라우드를 먼저 읽는다. 못 읽으면 올리지 않는다(나중에 다시).
      final remote = await CloudSync.instance.pull().timeout(const Duration(seconds: 15));
      if (remote != null) {
        final (r, _) = remote;
        if (r.skippedItems > 0) {
          syncError = _updateNeeded;
          return;
        }
        // 2) 다른 기기의 운동 기록·헬스장 수정을 먼저 합친다.
        if (_mergeSafe(from: r, into: _data) > 0) {
          _mergeProgress(r);
          _snapshotEntities();
          await _store.save(_data);
          notifyListeners();
        }
        // 3) 그래도 클라우드 쪽이 더 많아 보이면(완료 기록·헬스장 수) 덮어쓰기 전에 클라우드 것을 따로 저장.
        final rDone = r.plans.where((p) => p.isFinished).length;
        final lDone = _data.plans.where((p) => p.isFinished).length;
        if (rDone > lDone || r.gyms.length > _data.gyms.length) {
          try {
            await CloudSync.instance.saveBackup(r, label: '덮어쓰기 전 자동 저장', auto: true);
          } catch (_) {}
        }
      }
      await CloudSync.instance.push(_data);
      _data.unsynced = false;
      await _store.save(_data);
      try {
        await _publishPublic();
      } catch (_) {}
      lastSyncedAt = DateTime.now();
    } catch (e) {
      syncError = '업로드 대기 중(다음에 다시 올려요): $e';
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  /// 앱으로 돌아왔을 때: 다른 기기 변경을 받아 합치고, 못 올린 게 있으면 올린다.
  Future<void> resumeSync() async {
    if (!cloudSignedIn || !_initialSyncDone || syncing) return;
    try {
      await _pullIfNewer();
    } catch (_) {}
    if (_data.unsynced) await _pushNow();
    if (SupaSync.enabled) unawaited(_supaPush());
  }

  /// 클라우드가 로컬보다 최신이면 내려받아 교체.
  Future<bool> _pullIfNewer({DateTime? baseline}) async {
    final remote = await CloudSync.instance.pull();
    if (remote == null) return false;
    final (data, _) = remote;
    if (data.skippedItems > 0) {
      // 클라우드에 이 버전이 모르는 데이터가 있다 → 받지도 올리지도 않는다.
      syncError = _updateNeeded;
      notifyListeners();
      return false;
    }
    // 클라우드가 더 최신이면 그걸 기준으로 하되, 이 기기에만 있는 운동 기록·더 최근에 고친 헬스장/프로필은 지킨다.
    // (앱을 연 직후 자동으로 바뀐 것 때문에 이 기기가 '더 최신'으로 보이지 않게 [baseline]=불러온 시각과 비교)
    final base = baseline ?? _data.updatedAt;
    if (data.updatedAt.isAfter(base)) {
      final local = _data;
      final rescued = _mergeSafe(from: local, into: data);
      final aw = _awakenSnapshot();
      _data = data;
      _restoreAwaken(aw);
      _mergeProgress(local);
      if (rescued > 0) _data.updatedAt = DateTime.now();
      _snapshotEntities();
      await _store.save(_data);
      lastSyncedAt = DateTime.now();
      notifyListeners();
      if (rescued > 0 && cloudSignedIn) _pushDebounce(_pushNow);
      return true;
    }
    // 내 쪽이 더 최신이어도, 클라우드에만 있는 운동 기록·헬스장 수정은 가져온다.
    final pulledBack = _mergeSafe(from: data, into: _data);
    if (pulledBack > 0) {
      _mergeProgress(data);
      _snapshotEntities();
      _data.updatedAt = DateTime.now();
      await _store.save(_data);
      notifyListeners();
      if (_initialSyncDone) _pushDebounce(_pushNow);
      return true;
    }
    return false;
  }

  /// 이메일/비밀번호 로그인 또는 가입.
  Future<String> cloudSignIn(String email, String password, {bool create = false}) =>
      _cloudAuth(() => create
          ? CloudSync.instance.signUp(email, password)
          : CloudSync.instance.signIn(email, password));

  /// 구글(Gmail) 로그인.
  Future<String> cloudSignInWithGoogle() =>
      _cloudAuth(() => CloudSync.instance.signInWithGoogle());

  /// 인증 뒤 데이터 합치기. 반환값은 사용자에게 보여줄 결과 메시지.
  ///
  /// - 클라우드에 데이터가 있으면 그걸 기준으로 하고, 이 기기에만 있던 것은 합친다.
  /// - 클라우드가 비어 있으면 지금 기기의 데이터를 올린다(첫 가입).
  Future<String> _cloudAuth(Future<void> Function() auth) async {
    if (!cloudAvailable) throw CloudException('클라우드가 설정되지 않았습니다.');
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      await auth();
      final remote = await CloudSync.instance.pull();
      if (remote != null && remote.$1.skippedItems > 0) {
        throw CloudException('계정 데이터에 이 앱 버전이 모르는 내용이 있어요. 앱을 최신 버전으로 업데이트한 뒤 로그인하세요.');
      }
      String msg;
      if (remote != null && !remote.$1.isEmpty) {
        final local = _data;
        final aw = _awakenSnapshot();
        _data = remote.$1;
        _restoreAwaken(aw);
        _mergeFrom(local);
        _snapshotEntities();
        msg = '계정의 데이터를 불러왔어요. 이제 어느 기기에서든 같은 데이터를 봅니다.';
      } else {
        msg = _data.isEmpty ? '환영합니다! 헬스장 기구를 등록하고 루틴을 만들어 보세요.' : '로그인 완료. 이 기기의 데이터를 계정에 올렸어요.';
      }
      _ensureProfileForAccount();
      _authed = true;
      _data.updatedAt = DateTime.now();
      _data.unsynced = true;
      _initialSyncDone = true;
      await _store.save(_data);
      await _pushNow();
      lastSyncedAt = DateTime.now();
      notifyListeners();
      await refreshInbox();
      unawaited(_supaOnStart());
      return msg;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  /// 이 기기에만 있던 프로필/헬스장/계획/진행을 현재 데이터에 합친다(같은 것은 현재 우선).
  /// 운동 진행 정도: 완료 > 세트 체크/시작 > 손 안 댐 > 휴식 처리.
  static int _progressRank(DayPlan p) {
    if (p.isFinished) return 3;
    if (p.startedAt != null || p.exercises.any((e) => e.anyCompleted)) return 2;
    if (p.skipped || p.isRest) return 0;
    return 1;
  }

  static String _unstartKey(DayPlan p) => 'unstart:${p.userId}|${dateKey(p.date)}';

  /// 시작 취소한 날: 취소 전에 시작된 복사본(다른 기기·클라우드)은 '시작 안 함'으로 친다(되살아나지 않게).
  static int _rankWith(DayPlan p, Map<String, DateTime> deleted) {
    final r = _progressRank(p);
    if (r != 2) return r;
    final t = deleted[_unstartKey(p)];
    if (t != null && !(p.startedAt ?? p.date).isAfter(t)) return 1;
    return r;
  }

  /// [from]에만 있거나 [from] 쪽이 더 진행된(운동 기록이 있는) 날의 계획을 [into]로 옮긴다. 옮긴 수.
  int _keepRecordedPlans({required AppData from, required AppData into}) {
    var n = 0;
    // 일부러 지운 표시를 합치고, 그보다 오래된 기록은 되살리지 않는다.
    for (final e in from.deleted.entries) {
      final cur = into.deleted[e.key];
      if (cur == null || e.value.isAfter(cur)) into.deleted[e.key] = e.value;
    }
    bool deletedLater(DayPlan p) {
      final del = into.deleted['${p.userId}|${dateKey(p.date)}'];
      return del != null && !(p.finishedAt ?? p.startedAt ?? p.date).isAfter(del);
    }
    final before = into.plans.length;
    into.plans.removeWhere((p) => _progressRank(p) >= 2 && deletedLater(p));
    n += before - into.plans.length;
    for (final p in from.plans) {
      // 시작 취소한 쪽(from)이 이기게: 상대 쪽 복사본이 취소 전에 시작된 것이면 취소한 상태로.
      if (_progressRank(p) < 2) {
        final i = into.plans.indexWhere((x) => x.userId == p.userId && dateKey(x.date) == dateKey(p.date));
        if (i >= 0 && _progressRank(into.plans[i]) == 2 && _rankWith(into.plans[i], into.deleted) < 2) {
          into.plans[i] = p;
          n++;
        }
        continue;
      }
      if (_rankWith(p, into.deleted) < 2 || deletedLater(p)) continue;
      final i = into.plans.indexWhere((x) => x.userId == p.userId && dateKey(x.date) == dateKey(p.date));
      if (i < 0) {
        into.plans.add(p);
        n++;
      } else if (_rankWith(into.plans[i], into.deleted) < _rankWith(p, into.deleted)) {
        into.plans[i] = p;
        n++;
      }
    }
    return n;
  }

  /// 운동별 진행(작업 무게)은 더 최근에 한 쪽을 남긴다.
  void _mergeProgress(AppData other) {
    for (final e in other.progress.entries) {
      final target = _data.progress.putIfAbsent(e.key, () => {});
      for (final p in e.value.entries) {
        final cur = target[p.key];
        final a = cur?.lastPerformed, b = p.value.lastPerformed;
        if (cur == null || (b != null && (a == null || b.isAfter(a)))) target[p.key] = p.value;
      }
    }
  }

  void _mergeFrom(AppData local) {
    for (final p in local.profiles) {
      if (!_data.profiles.any((x) => x.id == p.id)) _data.profiles.add(p);
    }
    for (final g in local.gyms) {
      if (!_data.gyms.any((x) => x.id == g.id)) _data.gyms.add(g);
    }
    for (final pl in local.plans) {
      final dup = _data.plans.any((x) =>
          x.id == pl.id || (x.userId == pl.userId && dateKey(x.date) == dateKey(pl.date)));
      if (!dup) _data.plans.add(pl);
    }
    for (final e in local.progress.entries) {
      final target = _data.progress.putIfAbsent(e.key, () => {});
      for (final p in e.value.entries) {
        target.putIfAbsent(p.key, () => p.value);
      }
    }
    _data.currentUserId ??= local.currentUserId;
    if (_data.currentUserId != null && !_data.profiles.any((p) => p.id == _data.currentUserId)) {
      _data.currentUserId = _data.profiles.firstOrNull?.id;
    }
  }

  Future<void> cloudSignOut() async {
    if (!cloudAvailable) return;
    _pushDebounce.cancel();
    _supaDebounce.cancel();
    _supaHashes.clear();
    for (final s in _chatSubs.values) {
      s.cancel();
    }
    _chatSubs.clear();
    _chatLatest.clear();
    await CloudSync.instance.signOut();
    _authed = false; // 로그인 화면으로
    notifyListeners();
  }

  Future<void> cloudResetPassword(String email) => CloudSync.instance.resetPassword(email);

  /// 수동 동기화: 더 최신이면 내려받고, 아니면 올린다.
  Future<String> syncNow() async {
    if (!cloudSignedIn) return '계정에 로그인되어 있지 않아요.';
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      final pulled = await _pullIfNewer();
      syncing = false;
      await _pushNow();
      if (syncError != null) return syncError!;
      lastSyncedAt = DateTime.now();
      return pulled ? '다른 기기의 최신 데이터를 받아 합치고 올렸어요.' : '이 기기의 데이터를 올렸어요.';
    } catch (e) {
      syncError = '동기화 실패: $e';
      return syncError!;
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  // ───────── 인증 / 프로필 ─────────

  bool checkCode(String code) => code.trim() == _data.accessCode;

  Future<bool> login(String profileId, String code) async {
    if (!checkCode(code)) return false;
    if (!_data.profiles.any((p) => p.id == profileId)) return false;
    _data.currentUserId = profileId;
    _authed = true;
    await _save();
    return true;
  }

  Future<UserProfile?> createProfile(String name, String code) async {
    if (!checkCode(code) || name.trim().isEmpty) return null;
    final p = UserProfile(id: newId(), name: name.trim(), onboarded: false);
    if (_data.gyms.isNotEmpty) p.activeGymId = _data.gyms.first.id;
    _data.profiles.add(p);
    _data.currentUserId = p.id;
    _authed = true;
    await _save();
    return p;
  }

  /// 앱 로그아웃. 계정에 로그인돼 있으면 계정도 함께 로그아웃한다.
  Future<void> logout() async {
    if (cloudSignedIn) {
      await cloudSignOut();
      return;
    }
    _authed = false;
    notifyListeners();
  }

  Future<void> updateProfile(void Function(UserProfile) edit) async {
    final u = currentUser;
    if (u == null) return;
    final sectionsBefore = u.sectionOrder.join(',');
    edit(u);
    // 구역 순서를 바꾸면 오늘부터 아직 안 끝낸 루틴도 그 순서로 바로 맞춘다.
    if (u.sectionOrder.join(',') != sectionsBefore) {
      for (final p in myPlans) {
        if (p.ordered || p.isFinished || p.date.isBefore(today) || p.exercises.length < 2) continue;
        final sorted = SessionGenerator.sortSections(p.exercises, u.sectionOrder);
        p.exercises
          ..clear()
          ..addAll(sorted);
      }
    }
    if (u.levelAuto) {
      final a = LevelAssessor.assess(u);
      if (a.hasData) u.level = a.level;
    }
    // 슬라이더 드래그처럼 연속 입력은 화면만 바로 갱신하고 저장은 잠깐 모아서 한 번에.
    _data.updatedAt = DateTime.now();
    notifyListeners();
    _profileSaveDebounce(() => _save());
  }

  final _profileSaveDebounce = Debouncer(const Duration(milliseconds: 400));

  // ───────── 체성분·3대 기록 이력 ─────────

  /// 새로 잰 체성분을 기록하고 현재 값으로 쓴다. 잰 것만 넘기면 된다.
  Future<void> addBodyMeasurement({double? weightKg, double? skeletalMuscleKg, double? bodyFatPct, DateTime? date}) async {
    if (weightKg == null && skeletalMuscleKg == null && bodyFatPct == null) return;
    await updateProfile((p) {
      p.bodyLog
        ..add(BodyEntry(date: date ?? DateTime.now(), weightKg: weightKg, skeletalMuscleKg: skeletalMuscleKg, bodyFatPct: bodyFatPct))
        ..sort((a, b) => a.date.compareTo(b.date));
      _applyLatestBody(p);
    });
  }

  Future<void> removeBodyEntry(BodyEntry e) async {
    await updateProfile((p) {
      p.bodyLog.remove(e);
      _applyLatestBody(p);
    });
  }

  /// 항목별로 가장 최근에 잰 값을 현재 값으로.
  static void _applyLatestBody(UserProfile p) {
    for (final e in p.bodyLog.reversed) {
      if (e.weightKg != null) {
        p.weightKg = e.weightKg!;
        break;
      }
    }
    final smm = p.bodyLog.lastWhere((e) => e.skeletalMuscleKg != null, orElse: () => BodyEntry(date: DateTime(0)));
    if (smm.skeletalMuscleKg != null) p.skeletalMuscleKg = smm.skeletalMuscleKg;
    final fat = p.bodyLog.lastWhere((e) => e.bodyFatPct != null, orElse: () => BodyEntry(date: DateTime(0)));
    if (fat.bodyFatPct != null) p.bodyFatPct = fat.bodyFatPct;
  }

  /// 3대+OHP 기록을 새로 남긴다(직접 입력). [kg]가 null이면 기록을 지운다(추정으로 돌아감).
  Future<void> setLiftRecord(String lift, double? kg, {DateTime? date}) async {
    await updateProfile((p) {
      p.setLiftRecord(lift, kg);
      if (kg != null) p.liftLog.add(LiftEntry(date: date ?? DateTime.now(), lift: lift, kg: kg));
    });
  }

  Future<void> removeLiftEntry(LiftEntry e) async {
    await updateProfile((p) {
      p.liftLog.remove(e);
      // 지운 게 현재 기록이었다면 남은 것 중 가장 최근 값으로.
      final rest = p.liftLog.where((x) => x.lift == e.lift).toList()..sort((a, b) => a.date.compareTo(b.date));
      if (p.liftRecord(e.lift) == e.kg) p.setLiftRecord(e.lift, rest.isEmpty ? null : rest.last.kg);
    });
  }

  /// 운동 기록에서 3대+OHP 추정 1RM이 기존 기록보다 높으면 자동으로 갱신한다.
  /// 1~10회 세트만 보고, Epley 공식(무게×(1+횟수/30))으로 추정한다. 갱신한 메시지를 돌려준다.
  static List<String> applyLiftPrs(UserProfile u, DayPlan plan, DateTime now) {
    const lifts = {'bb_squat': 'squat', 'bb_bench': 'bench', 'deadlift': 'deadlift', 'ohp': 'ohp'};
    final msgs = <String>[];
    for (final pe in plan.exercises) {
      final lift = lifts[pe.exerciseId];
      if (lift == null || pe.warmup || pe.skipMine) continue;
      double best = 0;
      String? note;
      for (final st in pe.sets) {
        if (!st.completed) continue;
        final r = st.effectiveReps, w = st.effectiveWeight;
        if (r < 1 || r > 10 || w <= 0) continue;
        final e1 = r == 1 ? w : w * (1 + r / 30);
        if (e1 > best) {
          best = e1;
          note = '${w % 1 == 0 ? w.toInt() : w}kg×$r';
        }
      }
      if (best <= 0) continue;
      best = (best * 2).round() / 2; // 0.5kg 단위
      final old = u.liftRecord(lift);
      if (old != null && best <= old) continue;
      u.setLiftRecord(lift, best);
      u.liftLog.add(LiftEntry(date: now, lift: lift, kg: best, auto: true, note: note));
      final label = LiftEntry.labels[lift];
      msgs.add(old == null
          ? '🏆 $label 1RM 기록 등록: ${_kg(best)}kg ($note 기준 추정)'
          : '🏆 $label 1RM 갱신: ${_kg(old)} → ${_kg(best)}kg ($note 기준 추정)');
    }
    return msgs;
  }

  static String _kg(double v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);

  Future<void> deleteProfile(String id) async {
    if (id == currentUser?.id && awakening) {
      _notice('🔥 각성모드: 기간이 끝날 때까지 프로필을 지울 수 없어요.');
      return;
    }
    _data.profiles.removeWhere((p) => p.id == id);
    _data.plans.removeWhere((p) => p.userId == id);
    _data.progress.remove(id);
    if (_data.currentUserId == id) {
      _data.currentUserId = null;
      _authed = false;
    }
    await _save();
  }

  Future<void> setAccessCode(String code) async {
    if (code.trim().length < 4) return;
    _data.accessCode = code.trim();
    await _save();
  }

  // ───────── 헬스장 / 기구 ─────────

  Future<Gym> addGym(String name) async {
    final g = Gym(id: newId(), name: name.trim().isEmpty ? '내 헬스장' : name.trim());
    _data.gyms.add(g);
    currentUser?.activeGymId ??= g.id;
    await _save();
    return g;
  }

  /// 친구 헬스장을 내 목록으로 가져온다. [mode]: 'new'(새로 추가) · 'merge'(같은 이름의 내 헬스장에 기구 합치기, 내 설정 우선)
  /// · 'replace'(같은 이름의 내 헬스장 기구를 친구 데이터로 교체). 가져온 헬스장은 원본과 연결돼 '다시 동기화'할 수 있다.
  Future<Gym> importPartnerGym(PartnerLink from, PartnerGym g, {String mode = 'new', String? targetGymId}) async {
    var copies = [for (final e in g.equipment) GymEquipment.fromJson(e.toJson()..['hasPhoto'] = false)];
    // 친구가 아직 옛 버전이라 기구 데이터가 없으면 종류 목록으로라도 만든다(직접 등록한 기구만, 딸린 기능 제외).
    final fromTypes = copies.isEmpty;
    if (copies.isEmpty) {
      final implied = {for (final t in g.types) ...?impliedEquipment[t]};
      copies = [
        for (final t in g.types)
          if (t != EquipmentType.bodyweight && !implied.contains(t)) GymEquipment(id: newId(), type: t),
      ];
    }
    Gym target;
    if (mode != 'new' && targetGymId != null && gymById(targetGymId) != null) {
      target = gymById(targetGymId)!;
      // 교체 전에 지금 상태를 백업해 둔다. 받은 데이터가 비어 있으면 교체하지 않고 합치기만 한다.
      if (mode == 'replace') await _backupBefore('헬스장 교체 전 자동 저장');
      if (mode == 'replace' && !fromTypes) {
        target.equipment
          ..clear()
          ..addAll(copies);
      } else {
        // merge: 내게 없는 종류만 추가(같은 종류·같은 이름은 내 설정 유지)
        for (final c in copies) {
          final dup = target.equipment.any((e) => e.type == c.type && e.displayName == c.displayName);
          if (!dup) target.equipment.add(c);
        }
      }
    } else {
      target = Gym(id: newId(), name: g.name, equipment: copies);
      _data.gyms.add(target);
      currentUser?.activeGymId ??= target.id;
    }
    target.sharedFrom = from.uid;
    target.sharedGymId = g.id;
    target.sharedName = from.display;
    target.syncedAt = DateTime.now();
    // 원본 그대로 받았으면 원본의 수정 시각을, 합쳐서 내용이 달라졌으면 지금을(친구에게 '수정됨'으로 보이게).
    target.equipEditedAt = target.equipSignature == equipmentSignature(copies) ? g.editedAt : DateTime.now();
    _equipSig[target.id] = target.equipSignature;
    await _save();
    unawaited(syncEquipmentPhotos(force: true).catchError((_) {}));
    return target;
  }

  /// 연결된 친구 헬스장의 최신 기구 데이터로 교체(내가 찍은 사진은 기구 id 가 같으면 그대로).
  Future<String> resyncSharedGym(Gym gym) async {
    if (!gym.isShared || !cloudSignedIn) return '친구 헬스장과 연결된 곳이 아니에요.';
    final pp = await CloudSync.instance.fetchPartner(gym.sharedFrom!);
    // 기다리는 사이 클라우드 동기화로 헬스장 객체가 바뀌었을 수 있으니 다시 찾는다.
    final g = gymById(gym.id);
    if (g == null) return '헬스장을 찾지 못했어요.';
    final src = pp?.gyms.where((x) => x.id == g.sharedGymId).firstOrNull;
    if (src == null) return '${g.sharedName ?? '친구'} 님의 헬스장을 찾지 못했어요(삭제됐거나 아직 새 버전으로 접속 안 함).';
    // 친구 앱이 옛 버전이면 기구 데이터가 비어 온다. 그럴 땐 내 기구를 지우지 않는다.
    if (src.equipment.isEmpty) {
      return '${g.sharedName ?? '친구'} 님 앱이 아직 새 버전이 아니라 기구 데이터가 없어요. 지금 기구 ${g.equipment.length}개는 그대로 뒀어요.';
    }
    await _backupBefore('헬스장 동기화 전 자동 저장');
    final mine = {for (final e in g.equipment) if (e.hasPhoto) e.id: e.photoBy};
    g.equipment
      ..clear()
      ..addAll([
        for (final e in src.equipment)
          GymEquipment.fromJson(e.toJson()
            ..['hasPhoto'] = mine.containsKey(e.id)
            ..['photoBy'] = mine.containsKey(e.id) ? mine[e.id] : e.photoBy),
      ]);
    unawaited(syncEquipmentPhotos(force: true).catchError((_) {}));
    g.name = src.name;
    g.syncedAt = DateTime.now();
    g.equipEditedAt = src.editedAt;
    _equipSig[g.id] = g.equipSignature;
    await _save();
    return '${src.name} 기구 ${src.equipment.length}개를 ${g.sharedName ?? '친구'} 님 데이터로 맞췄어요.';
  }

  /// 연결된 친구 헬스장에서 온 '수정됨' 알림(동기화할지 묻는다).
  List<GymUpdate> gymUpdates = const [];
  DateTime? _gymCheckAt;

  /// 헬스장 id → 연결된 친구 헬스장들(바뀐 게 없어도). '친구 데이터로 동기화' 버튼용.
  Map<String, List<GymUpdate>> gymLinks = const {};

  /// 연결된 헬스장(내가 친구 것을 가져왔거나, 친구가 내 것을 가져간 곳)을 친구 공개 프로필과 비교해
  /// 친구가 더 최근에 기구를 고쳤으면 [gymUpdates]에 올린다. 자동으로 바꾸지 않고 사용자에게 묻는다.
  Future<void> checkLinkedGyms({bool force = false}) async {
    if (!cloudSignedIn || gyms.isEmpty) return;
    final now = DateTime.now();
    if (!force && _gymCheckAt != null && now.difference(_gymCheckAt!).inMinutes < 10) return;
    _gymCheckAt = now;
    final myUid = CloudSync.instance.user!.uid;
    final out = <GymUpdate>[];
    final links = <String, List<GymUpdate>>{};
    var photoHint = false;
    for (final p in partners.where((p) => !p.pending)) {
      PartnerProfile? pp;
      try {
        pp = await CloudSync.instance.fetchPartner(p.uid).timeout(const Duration(seconds: 10));
      } catch (_) {
        continue;
      }
      if (pp == null) continue;
      for (final rg in pp.gyms) {
        for (final g in gyms) {
          final linked = (g.sharedFrom == p.uid && g.sharedGymId == rg.id) || (rg.linkFrom == myUid && rg.linkGym == g.id);
          if (linked && rg.equipment.isNotEmpty) {
            links.putIfAbsent(g.id, () => []).add(GymUpdate(gym: g, friendUid: p.uid, friendName: p.display, remote: rg));
            // 친구가 찍어 올린 사진: 내가 따로 찍은 게 없는 같은 기구면 받아 오게 표시만(기구 내용은 안 바꿈).
            for (final re in rg.equipment) {
              if (re.photoBy == null) continue;
              for (final e in g.equipment.where((e) => e.id == re.id && !e.hasPhoto && e.photoBy != re.photoBy)) {
                e.photoBy = re.photoBy;
                photoHint = true;
              }
            }
          }
          final u = gymUpdateFor(g, p.uid, p.display, rg, myUid);
          if (u != null) out.add(u);
        }
      }
    }
    gymUpdates = out;
    gymLinks = links;
    notifyListeners();
    if (photoHint) await _save();
    unawaited(syncEquipmentPhotos().catchError((_) {}));
  }

  /// [g]와 친구 헬스장 [rg]가 연결돼 있고, 친구가 나보다 나중에 기구를 고쳤으면 알림을 만든다.
  static GymUpdate? gymUpdateFor(Gym g, String friendUid, String friendName, PartnerGym rg, String myUid) {
    final linked = (g.sharedFrom == friendUid && g.sharedGymId == rg.id) || (rg.linkFrom == myUid && rg.linkGym == g.id);
    final at = rg.editedAt;
    if (!linked || at == null || rg.equipment.isEmpty) return null;
    if (equipmentSignature(rg.equipment) == g.equipSignature) return null;
    final mine = g.equipEditedAt;
    if (mine != null && !at.isAfter(mine)) return null;
    final declined = g.syncDeclined[friendUid];
    if (declined != null && !at.isAfter(declined)) return null;
    return GymUpdate(gym: g, friendUid: friendUid, friendName: friendName, remote: rg);
  }

  /// 친구 수정 받아들이기: 기구를 친구 것으로 맞춘다(같은 기구의 내 사진 표시는 유지). 지금 상태는 먼저 백업.
  Future<void> acceptGymUpdate(GymUpdate u) async {
    await _backupBefore('헬스장 동기화 전 자동 저장');
    final g = gymById(u.gym.id);
    if (g == null) return;
    final mine = {for (final e in g.equipment) if (e.hasPhoto) e.id: e.photoBy};
    g.equipment
      ..clear()
      ..addAll([
        for (final e in u.remote.equipment)
          GymEquipment.fromJson(e.toJson()
            ..['hasPhoto'] = mine.containsKey(e.id)
            ..['photoBy'] = mine.containsKey(e.id) ? mine[e.id] : e.photoBy),
      ]);
    unawaited(syncEquipmentPhotos(force: true).catchError((_) {}));
    g.equipEditedAt = u.remote.editedAt;
    g.syncedAt = DateTime.now();
    _equipSig[g.id] = g.equipSignature;
    gymUpdates = [for (final x in gymUpdates) if (x.gym.id != u.gym.id || x.friendUid != u.friendUid) x];
    await _save();
  }

  /// 이번 수정은 동기화하지 않는다(친구가 또 고치면 다시 묻는다).
  Future<void> declineGymUpdate(GymUpdate u) async {
    final g = gymById(u.gym.id);
    if (g != null && u.remote.editedAt != null) g.syncDeclined[u.friendUid] = u.remote.editedAt!;
    gymUpdates = [for (final x in gymUpdates) if (x.gym.id != u.gym.id || x.friendUid != u.friendUid) x];
    await _save();
  }

  /// 위험한 덮어쓰기 전에 클라우드 백업 슬롯에 지금 상태를 남긴다(실패해도 진행).
  Future<void> _backupBefore(String label) async {
    if (!cloudSignedIn || _data.isEmpty) return;
    try {
      await CloudSync.instance.saveBackup(_data, label: label, auto: true);
    } catch (_) {}
  }

  /// 백업 슬롯에서 이 헬스장의 기구 목록만 꺼내 본다(같은 id, 없으면 같은 이름). 없으면 null.
  Future<List<GymEquipment>?> gymEquipmentInBackup(BackupInfo b, Gym g) async {
    final data = await CloudSync.instance.loadBackup(b.id);
    if (data == null) return null;
    final old = data.gyms.where((x) => x.id == g.id).firstOrNull ??
        data.gyms.where((x) => Gym.nameKey(x.name) == Gym.nameKey(g.name)).firstOrNull;
    return old?.equipment;
  }

  /// 이 헬스장의 기구만 백업 때 상태로 되돌린다(다른 기록은 그대로). 지금 상태는 먼저 백업한다.
  Future<void> restoreGymEquipment(Gym gym, List<GymEquipment> equipment) async {
    await _backupBefore('기구 되살리기 전 자동 저장');
    final g = gymById(gym.id);
    if (g == null) return;
    g.equipment
      ..clear()
      ..addAll([for (final e in equipment) GymEquipment.fromJson(e.toJson())]);
    await _save();
  }

  /// 관리자(겹치는 헬스장 데이터를 정리할 사람). 계정 이메일로 판단한다.
  static const adminEmail = 'ehdnsdlfkrh@gmail.com';
  bool get isAdmin => cloudSignedIn && (CloudSync.instance.email?.toLowerCase() == adminEmail);

  // ── 공식(관리자 인증) 헬스장 ──

  List<OfficialGym> officialGyms = const [];
  DateTime? _officialAt;
  String? officialError;

  /// 공식 헬스장 목록 받기(10분에 한 번, [force]면 바로).
  Future<void> loadOfficialGyms({bool force = false}) async {
    if (!cloudSignedIn) return;
    final now = DateTime.now();
    if (!force && _officialAt != null && now.difference(_officialAt!).inMinutes < 10) return;
    try {
      final rows = await CloudSync.instance.listOfficialGyms();
      officialGyms = [for (final r in rows) OfficialGym.fromJson(r)]..sort((a, b) => a.name.compareTo(b.name));
      officialError = null;
      _officialAt = now;
      if (_linkOfficialGyms()) await _save();
    } catch (e) {
      officialError = '$e';
    }
    notifyListeners();
  }

  /// 공식 연결이 없는 내 헬스장인데 기구 목록이 공식 헬스장과 똑같으면 연결(다른 기기에서 올렸거나 연결이 안 넘어온 경우).
  bool _linkOfficialGyms() {
    var changed = false;
    for (final g in _data.gyms) {
      if (g.officialId != null || g.equipment.isEmpty) continue;
      final sig = g.equipSignature;
      final o = officialGyms.where((o) => o.equipSignature == sig && !_data.gyms.any((x) => x.officialId == o.id)).firstOrNull;
      if (o == null) continue;
      g.officialId = o.id;
      g.officialAt = o.updatedAt;
      changed = true;
    }
    return changed;
  }

  OfficialGym? officialOf(Gym g) => g.officialId == null ? null : officialGyms.where((o) => o.id == g.officialId).firstOrNull;

  /// 내 헬스장 기구가 공식 데이터와 같으면 인증.
  bool isVerifiedGym(Gym g) {
    final o = officialOf(g);
    return o != null && o.equipSignature == g.equipSignature;
  }

  /// 공식 데이터가 내 헬스장보다 새로 바뀌었으면 그 공식 헬스장.
  OfficialGym? officialUpdateFor(Gym g) {
    final o = officialOf(g);
    if (o == null || o.equipSignature == g.equipSignature) return null;
    final at = o.updatedAt;
    if (at == null || (g.officialAt != null && !at.isAfter(g.officialAt!))) return null;
    return o;
  }

  /// 관리자: 내 헬스장을 공식 헬스장으로 등록·갱신(기구 목록은 지금 그대로 인증).
  Future<String?> publishOfficialGym(Gym g, {required String name, required String region, required String address, double? lat, double? lng}) async {
    if (!isAdmin) return '관리자 계정만 할 수 있어요.';
    final now = DateTime.now();
    // 같은 이름의 공식 헬스장이 이미 있으면 새로 만들지 않고 그걸 갱신(중복 방지).
    final same = g.officialId == null ? officialGyms.where((x) => Gym.nameKey(x.name) == Gym.nameKey(name)).firstOrNull : null;
    final o = OfficialGym(
      id: g.officialId ?? same?.id ?? 'og${now.millisecondsSinceEpoch}',
      name: name,
      region: region,
      address: address,
      lat: lat,
      lng: lng,
      equipment: [for (final e in g.equipment) GymEquipment.fromJson(e.toJson())],
      verifiedAt: now,
      updatedAt: now,
    );
    try {
      await CloudSync.instance.saveOfficialGym(o.toJson());
    } catch (e) {
      return '저장하지 못했어요: $e';
    }
    g.officialId = o.id;
    g.officialAt = now;
    await _save();
    await loadOfficialGyms(force: true);
    return null;
  }

  Future<void> unpublishOfficialGym(Gym g) async {
    if (!isAdmin || g.officialId == null) return;
    try {
      await CloudSync.instance.deleteOfficialGym(g.officialId!);
    } catch (_) {}
    g.officialId = null;
    g.officialAt = null;
    await _save();
    await loadOfficialGyms(force: true);
  }

  /// 공식 헬스장을 내 헬스장으로 추가(이미 있으면 그걸). 기구 id가 같아 사진도 같이 받는다.
  Future<Gym> addOfficialGym(OfficialGym o, {bool makeActive = true}) async {
    final have = _data.gyms.where((g) => g.officialId == o.id).firstOrNull;
    if (have != null) {
      if (makeActive) currentUser?.activeGymId = have.id;
      await _save();
      return have;
    }
    final g = Gym(
      id: newId(),
      name: o.name,
      equipment: [for (final e in o.equipment) GymEquipment.fromJson(e.toJson()..['hasPhoto'] = false)],
      officialId: o.id,
      officialAt: o.updatedAt,
    );
    g.equipEditedAt = o.updatedAt;
    _data.gyms.add(g);
    if (makeActive || currentUser?.activeGymId == null) currentUser?.activeGymId = g.id;
    _equipSig[g.id] = g.equipSignature;
    await _save();
    unawaited(syncEquipmentPhotos(force: true).catchError((_) {}));
    return g;
  }

  /// 공식 데이터로 내 헬스장 기구 맞추기(같은 기구의 내 사진은 유지). 지금 상태는 먼저 백업.
  Future<void> applyOfficialUpdate(Gym g) async {
    final o = officialOf(g);
    if (o == null) return;
    await _backupBefore('공식 헬스장 업데이트 전 자동 저장');
    final mine = {for (final e in g.equipment) if (e.hasPhoto) e.id: e.photoBy};
    g.equipment
      ..clear()
      ..addAll([
        for (final e in o.equipment)
          GymEquipment.fromJson(e.toJson()
            ..['hasPhoto'] = mine.containsKey(e.id)
            ..['photoBy'] = mine.containsKey(e.id) ? mine[e.id] : e.photoBy),
      ]);
    g.officialAt = o.updatedAt;
    g.equipEditedAt = o.updatedAt;
    _equipSig[g.id] = g.equipSignature;
    await _save();
    unawaited(syncEquipmentPhotos(force: true).catchError((_) {}));
  }

  /// 같은 이름의 헬스장을 가진 사람들(나 + 친구들)을 묶는다. 관리자 정리 화면용.
  Future<List<SharedGymGroup>> sharedGymGroups() async {
    final out = <String, SharedGymGroup>{};
    final myUid = CloudSync.instance.user!.uid;
    for (final g in gyms) {
      out.putIfAbsent(Gym.nameKey(g.name), () => SharedGymGroup(g.name)).entries.add(SharedGymEntry(myUid, currentUser?.name ?? '나', g.id, g.name, g.equipment.length));
    }
    // 친구 프로필은 한꺼번에 받는다(한 명씩이면 친구 수 × 최대 12초).
    final friends = partners.where((p) => !p.pending).toList();
    final profiles = await Future.wait([
      for (final p in friends) CloudSync.instance.fetchPartner(p.uid).then<PartnerProfile?>((v) => v).catchError((_) => null),
    ]);
    for (var i = 0; i < friends.length; i++) {
      final p = friends[i];
      for (final g in profiles[i]?.gyms ?? const <PartnerGym>[]) {
        out.putIfAbsent(Gym.nameKey(g.name), () => SharedGymGroup(g.name)).entries.add(SharedGymEntry(p.uid, p.display, g.id, g.name, g.equipment.length));
      }
    }
    // 대표 목록을 못 읽어도(서버 규칙 미반영·네트워크) 묶음은 보여준다.
    var canon = <String, Map<String, dynamic>>{};
    try {
      canon = await CloudSync.instance.listSharedGyms();
    } catch (_) {}
    for (final e in out.entries) {
      e.value.canonical = canon[e.key];
    }
    return out.values.toList()..sort((a, b) => b.entries.length.compareTo(a.entries.length));
  }

  Future<void> setCanonicalGym(SharedGymGroup group, SharedGymEntry e) async {
    await CloudSync.instance.setSharedGym(Gym.nameKey(group.name), {'owner': e.uid, 'ownerName': e.ownerName, 'gymId': e.gymId, 'name': e.gymName});
    group.canonical = {'owner': e.uid, 'ownerName': e.ownerName, 'gymId': e.gymId, 'name': e.gymName};
    notifyListeners();
  }

  Future<void> renameGym(String id, String name) async {
    final g = _data.gyms.where((g) => g.id == id).firstOrNull;
    if (g == null) return;
    g.name = name;
    await _save();
  }

  Future<void> deleteGym(String id) async {
    _data.gyms.removeWhere((g) => g.id == id);
    for (final p in _data.profiles) {
      if (p.activeGymId == id) p.activeGymId = _data.gyms.firstOrNull?.id;
    }
    await _save();
  }

  Future<void> setActiveGym(String id) async {
    await updateProfile((u) => u.activeGymId = id);
  }

  Future<void> addEquipment(String gymId, EquipmentType type,
      {String? name, double? maxWeight, String? note, LoadMechanism? mechanism, double? stepKg, List<EquipmentType>? extraTypes, String? brand, String? weightBasis, double? emptyKg, bool another = false, CustomMove? move}) async {
    final g = _data.gyms.where((g) => g.id == gymId).firstOrNull;
    if (g == null) return;
    // '한 대 더': 같은 종류 기구를 하나 더. 이름이 겹치면 '… 2', '… 3'으로 붙여 중복 정리에서 지워지지 않게.
    if (another) {
      final base = (name == null || name.trim().isEmpty) ? type.label : name.trim();
      var label = base;
      var n = 2;
      while (g.equipment.any((e) => e.type == type && e.displayName == label)) {
        label = '$base $n';
        n++;
      }
      name = label;
    }
    // 같은 종류·같은 이름 기구가 이미 있으면 또 넣지 않는다(중복 방지).
    final label = (name == null || name.trim().isEmpty) ? type.label : name.trim();
    if (g.equipment.any((e) => e.type == type && e.displayName == label)) return;
    g.equipment.add(GymEquipment(
        id: newId(), type: type, customName: name, maxWeightKg: maxWeight, note: note, mechanism: mechanism, stepKg: stepKg,
        extraTypes: extraTypes, brand: brand, weightBasis: weightBasis, emptyKg: emptyKg)
      ..move = move);
    await _save();
  }

  Future<void> updateEquipment(String gymId, GymEquipment eq) async {
    final g = _data.gyms.where((g) => g.id == gymId).firstOrNull;
    if (g == null) return;
    final i = g.equipment.indexWhere((e) => e.id == eq.id);
    if (i >= 0) g.equipment[i] = eq;
    await _save();
  }

  /// 기구를 추가하고 새 기구 id를 돌려준다(운동 추가 화면의 '기구 추가 / 취소' 토글용).
  Future<String?> addEquipmentReturningId(String gymId, EquipmentType type) async {
    final g = gymById(gymId);
    if (g == null) return null;
    final dup = g.equipment.where((e) => e.type == type && e.customName == null).firstOrNull;
    if (dup != null) return null;
    final e = GymEquipment(id: newId(), type: type);
    g.equipment.add(e);
    await _save();
    return e.id;
  }

  /// 기구 실물 사진 저장/삭제. 이 기기에 저장하고, 로그인돼 있으면 클라우드에도 올려 친구가 받아 갈 수 있게 한다.
  Future<void> setEquipmentPhoto(String gymId, String equipmentId, Uint8List? bytes) async {
    final e = _data.gyms.where((g) => g.id == gymId).firstOrNull?.equipment.where((e) => e.id == equipmentId).firstOrNull;
    if (e == null) return;
    final me = PhotoCloud.uid;
    if (bytes == null) {
      await photos.deletePhoto(equipmentId);
      if (e.photoBy != null && e.photoBy == me) unawaited(PhotoCloud.remove(equipmentId));
      _samePhotoEverywhere(equipmentId, false, null);
    } else {
      await photos.savePhoto(equipmentId, bytes);
      final up = await PhotoCloud.upload(equipmentId, bytes);
      _samePhotoEverywhere(equipmentId, true, up ? me : null);
    }
    await _save();
  }

  /// 같은 기구 id(친구에게서 가져온 헬스장 복사본 등)는 사진을 같이 쓴다.
  void _samePhotoEverywhere(String equipmentId, bool has, String? by) {
    for (final g in _data.gyms) {
      for (final x in g.equipment) {
        if (x.id != equipmentId) continue;
        x.hasPhoto = has;
        x.photoBy = by;
      }
    }
  }

  bool _photoSyncRunning = false;
  DateTime? _photoSyncAt;

  /// 사진 맞추기(같은 계정의 다른 기기·친구 모두):
  /// 이 기기에 있는 내 사진 중 아직 안 올린 건 올리고, 사진은 있다는데 이 기기에 파일이 없으면 찍은 사람 것을 받아 둔다.
  Future<void> syncEquipmentPhotos({bool force = false}) async {
    if (_photoSyncRunning || !cloudSignedIn || !PhotoCloud.ready) return;
    final now = DateTime.now();
    if (!force && _photoSyncAt != null && now.difference(_photoSyncAt!).inMinutes < 2) return;
    _photoSyncAt = now;
    _photoSyncRunning = true;
    var changed = false;
    try {
      final me = PhotoCloud.uid;
      final seen = <String>{};
      for (final g in _data.gyms.toList()) {
        for (final e in g.equipment.toList()) {
          if (!seen.add(e.id)) continue;
          if (!e.hasPhoto && e.photoBy == null) continue;
          final local = await photos.loadPhoto(e.id);
          if (local != null) {
            if (e.photoBy == null && await PhotoCloud.upload(e.id, local)) {
              _samePhotoEverywhere(e.id, true, me);
              changed = true;
            } else if (!e.hasPhoto) {
              _samePhotoEverywhere(e.id, true, e.photoBy);
              changed = true;
            }
          } else if (e.photoBy != null) {
            final b = await PhotoCloud.download(e.photoBy!, e.id);
            if (b != null) {
              await photos.savePhoto(e.id, b);
              _samePhotoEverywhere(e.id, true, e.photoBy);
              changed = true;
            }
          }
        }
      }
    } finally {
      _photoSyncRunning = false;
    }
    if (changed) await _save();
  }

  /// 기구 3D 색상·커버 변경.
  Future<void> setEquipmentLook(String gymId, String equipmentId, {int? frame, int? pad, bool? shroud, bool reset = false}) async {
    final e = _data.gyms.where((g) => g.id == gymId).firstOrNull?.equipment.where((e) => e.id == equipmentId).firstOrNull;
    if (e == null) return;
    if (reset) {
      e.frameColor = null;
      e.padColor = null;
      e.shroud = null;
    } else {
      if (frame != null) e.frameColor = frame;
      if (pad != null) e.padColor = pad;
      if (shroud != null) e.shroud = shroud;
    }
    await _save();
  }

  Future<void> removeEquipment(String gymId, String equipmentId) async {
    final g = _data.gyms.where((g) => g.id == gymId).firstOrNull;
    if (g == null) return;
    g.equipment.removeWhere((e) => e.id == equipmentId);
    await _save();
  }

  /// 지운 기구 되돌리기(원래 자리에).
  Future<void> restoreEquipment(String gymId, GymEquipment eq, int index) async {
    final g = _data.gyms.where((g) => g.id == gymId).firstOrNull;
    if (g == null || g.equipment.any((e) => e.id == eq.id)) return;
    g.equipment.insert(index.clamp(0, g.equipment.length), eq);
    await _save();
  }

  /// 대중적인 헬스장 기본 구성을 한 번에 추가.
  Future<void> addStandardEquipment(String gymId) async {
    const standard = [
      EquipmentType.barbell,
      EquipmentType.dumbbell,
      EquipmentType.flatBench,
      EquipmentType.inclineBench,
      EquipmentType.squatRack,
      EquipmentType.smithMachine,
      EquipmentType.cableMachine,
      EquipmentType.latPulldown,
      EquipmentType.seatedRow,
      EquipmentType.chestPress,
      EquipmentType.legPress,
      EquipmentType.legExtension,
      EquipmentType.legCurl,
      EquipmentType.pullUpBar,
      EquipmentType.treadmill,
      EquipmentType.bike,
    ];
    final g = _data.gyms.where((g) => g.id == gymId).firstOrNull;
    if (g == null) return;
    final have = g.availableTypes;
    for (final t in standard) {
      if (!have.contains(t)) g.equipment.add(GymEquipment(id: newId(), type: t));
    }
    await _save();
  }

  // ───────── 계획 ─────────

  /// 내 운동 성향(프로필 + 최근 4주 기록).
  TrainingStyle get myStyle {
    final u = currentUser;
    return u == null ? const TrainingStyle(50, 30, 50) : TrainingStyle.of(u, myPlans);
  }

  /// 내 랭크(힘 + 최근 4주 꾸준함).
  Rank? get myRank {
    final u = currentUser;
    return u == null ? null : Rank.of(u, sessions4w: RecentSummary.of(myPlans).sessions);
  }

  /// 4주 전 시점의 내 성향(그때 기록이 있었을 때만). 지난달 대비 변화 표시용.
  TrainingStyle? get myStyleLastMonth {
    final u = currentUser;
    if (u == null) return null;
    final s = TrainingStyle.of(u, myPlans, now: DateTime.now().subtract(const Duration(days: 28)));
    return s.sessions == 0 ? null : s;
  }

  List<DayPlan> get myPlans {
    final u = currentUser;
    if (u == null) return const [];
    final list = _data.plans.where((p) => p.userId == u.id).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }

  DayPlan? planOn(DateTime date) {
    final k = dateKey(date);
    DayPlan? best;
    for (final p in myPlans) {
      if (dateKey(p.date) == k && (best == null || dayRank(p) >= dayRank(best))) best = p;
    }
    return best;
  }

  /// 날짜별 루틴(한 날짜에 여러 개가 저장돼 있으면 [dayRank]가 높은 것). 화면마다 같은 것을 보여주게.
  Map<String, DayPlan> get plansByDay {
    final m = <String, DayPlan>{};
    for (final p in myPlans) {
      final k = dateKey(p.date);
      final cur = m[k];
      if (cur == null || dayRank(p) >= dayRank(cur)) m[k] = p;
    }
    return m;
  }

  /// 같은 날짜에 루틴이 둘 이상일 때 남길 우선순위: 완료 > 시작 > 파트너 날 > 직접 고친 것 > 나중 것.
  static int dayRank(DayPlan p) =>
      (p.isFinished ? 8 : 0) + (p.exercises.any((e) => e.anyCompleted) || p.startedAt != null ? 4 : 0) +
      (p.partnerName != null ? 2 : 0) + (p.custom ? 1 : 0);

  /// 한 날짜에 루틴이 여러 개 저장돼 있으면(동기화·가져오기 경합) 하나만 남긴다.
  bool _dedupeDays() {
    final keepers = plansByDay.values.toSet();
    final u = currentUser;
    final before = _data.plans.length;
    _data.plans.removeWhere((p) => p.userId == u?.id && !keepers.contains(p));
    return _data.plans.length != before;
  }

  /// '오늘'로 볼 날짜.
  /// 1) 시작했지만 아직 끝내지 않은 운동이 있으면(시작 후 8시간 안) 그 운동의 날짜.
  ///    밤 11시에 시작해 새벽 1시까지 해도 시작한 날의 운동으로 남는다.
  /// 2) 아니면 하루 시작 시각(기본 새벽 4시) 전은 전날로 본다. 낮밤이 바뀐 사람은 내 정보에서 바꿀 수 있다.
  DateTime get today {
    final now = DateTime.now();
    final base = dateOnly(now.subtract(Duration(hours: (currentUser?.dayStartHour ?? 4).clamp(0, 12))));
    DayPlan? active;
    for (final p in myPlans) {
      final s = p.startedAt;
      if (s == null || p.isFinished || now.difference(s).inHours >= 8) continue;
      // 지난 날 기록을 나중에 입력하는 중인 날(이틀 이상 전)은 '오늘'이 아니다.
      if (dateOnly(p.date).isBefore(base.subtract(const Duration(days: 1))) || dateOnly(p.date).isAfter(base)) continue;
      if (active == null || s.isAfter(active.startedAt!)) active = p;
    }
    if (active != null) return dateOnly(active.date);
    return base;
  }

  DayPlan? get todayPlan => planOn(today);

  /// 사용자가 달력에서 체크한 휴식일(계획이 있는 날 중 '직접 설정' 휴식).
  Set<String> get manualRestDays => myPlans
      .where((p) => p.isRest && (p.title ?? '').contains('직접'))
      .map((p) => dateKey(p.date))
      .toSet();

  /// 기간 계획 생성. 이미 완료된 날은 건드리지 않는다.
  Future<List<DayPlan>> generatePlans({
    required DateTime from,
    required DateTime to,
    required Set<String> restDays,
  }) async {
    final u = currentUser;
    if (u == null) return [];
    final f = dateOnly(from);
    final t = dateOnly(to);

    final history = myPlans
        .where((p) => p.isFinished || p.date.isBefore(f))
        .toList();
    // 완료한 날과 파트너 운동일은 그대로 둔다(파트너와 같은 루틴이어야 하므로).
    final fixed = <String, DayPlan>{
      for (final p in myPlans)
        if ((p.isFinished || p.partnerName != null || p.custom || p.skipped || awakeningOn(p.date)) && !p.date.isBefore(f) && !p.date.isAfter(t)) dateKey(p.date): p,
    };
    final keep = fixed.keys.toSet();

    // 날짜별로 다른 헬스장을 지정해 둔 날은 그 헬스장 기구로 다시 짠다.
    final dayAvailable = <String, Set<EquipmentType>>{};
    final dayGym = <String, String>{};
    for (final p in myPlans) {
      final k = dateKey(p.date);
      if (p.date.isBefore(f) || p.date.isAfter(t) || keep.contains(k)) continue;
      final g = gymById(p.gymId);
      if (g != null) {
        dayAvailable[k] = g.availableTypes;
        dayGym[k] = g.id;
      }
    }

    final generated = Planner(PlannerInput(
      profile: u,
      from: f,
      to: t,
      restDays: restDays,
      available: availableEquipment,
      progress: progress,
      history: history,
      newId: newId,
      equipmentMax: equipmentMax,
      equipmentStep: equipmentStep,
      machines: machinesForGym(activeGym),
      machineLastUsed: machineLastUsed,
      fixed: fixed,
      dayAvailable: dayAvailable,
      dayGym: dayGym,
    )).build();

    _data.plans.removeWhere((p) =>
        p.userId == u.id &&
        !p.date.isBefore(f) &&
        !p.date.isAfter(t) &&
        !keep.contains(dateKey(p.date)));
    _data.plans.addAll(generated.where((p) => !keep.contains(dateKey(p.date))));
    await _save();
    return generated;
  }

  /// 특정 날을 휴식일로 토글. 완료된 날은 변경 불가.
  Future<void> toggleRestDay(DateTime date) async {
    final u = currentUser;
    if (u == null) return;
    final existing = planOn(date);
    if (existing != null && existing.isFinished) return;
    if (existing != null && awakeningOn(date)) {
      if (existing.skipped) {
        _notice('🔥 각성모드: 쉬기로 한 날의 루틴은 이미 다른 날로 옮겼어요. 운동을 더 하고 싶으면 휴식일에 추가해요.');
        return;
      }
      if (existing.isRest) {
        // 휴식일 → 운동일 추가는 OK(더 하는 건 괜찮다). 다른 날 루틴은 그대로.
        _data.plans.remove(existing);
        await regenerateDay(date);
        return;
      }
      final to = _awakenMove(existing);
      if (to == null) {
        _notice('🔥 각성모드: 남은 기간에 옮길 휴식일이 없어 쉴 수 없어요. 루틴은 다 끝내야 해요.');
        return;
      }
      await _save();
      _notice('쉬어도 돼요. 이 루틴은 ${to.month}/${to.day} 휴식일로 옮겼어요.');
      return;
    }
    // 지난 날은 기록만 바꾼다(앞으로의 계획은 다시 짜지 않는다).
    final past = dateOnly(date).isBefore(today);
    // 쉬기로 했던 운동일 → 다시 운동하기
    if (existing != null && existing.skipped) {
      existing.skipped = false;
      await _save();
      if (!past && u.restMode == 'shift') await rebalanceAround(dateOnly(date));
      return;
    }
    // 운동일을 쉬는 날로: 설정에 따라 루틴 유지(그 날만 휴식 표시) 또는 뒤로 밀기
    if (existing != null && !existing.isRest) {
      existing.skipped = true;
      await _save();
      if (!past && u.restMode == 'shift') await rebalanceAround(dateOnly(date));
      return;
    }
    if (existing != null && existing.isRest && past) {
      // 지난 휴식 표시 해제 → 계획 없음으로
      _data.plans.remove(existing);
      await _save();
      return;
    }
    if (existing != null && existing.isRest) {
      // 휴식 → 그날 하루만 운동으로 재생성하고 앞뒤를 다시 맞춘다
      _data.plans.remove(existing);
      await regenerateDay(date);
      await rebalanceAround(dateOnly(date));
      return;
    }
    if (existing != null) _data.plans.remove(existing);
    _data.plans.add(DayPlan(
      id: newId(),
      userId: u.id,
      date: dateOnly(date),
      kind: DayKind.rest,
      focus: const [],
      title: '휴식 (직접 설정)',
    ));
    await _save();
    // 쉬는 날이 생겼으니 그 부위가 빠지지 않게 이후(와 오늘 이후 앞쪽) 날짜를 다시 맞춘다.
    if (!past) await rebalanceAround(dateOnly(date));
  }

  /// 기록 복원 코드로 그 날을 '완료한 운동'으로 덮어쓴다. 그 날의 제목·파트너·헬스장 정보는 유지.
  Future<DayPlan?> restoreRecord(RecordCode rc) async {
    final u = currentUser;
    if (u == null) return null;
    final d = dateOnly(rc.date);
    var plan = planOn(d);
    if (plan == null) {
      final groups = <MuscleGroup>[];
      for (final x in rc.exercises) {
        final g = exerciseById(x.exerciseId)!.group;
        if (!groups.contains(g)) groups.add(g);
      }
      plan = DayPlan(
        id: newId(),
        userId: u.id,
        date: d,
        gymId: activeGym?.id,
        kind: DayKind.workout,
        focus: groups,
        exercises: [],
        title: focusTitle(groups),
      );
      _data.plans.add(plan);
    }
    final available = availableFor(plan);
    final list = <PlannedExercise>[];
    for (final x in rc.exercises) {
      final ex = exerciseById(x.exerciseId)!;
      final eq = ex.pickEquipment(available);
      final f = weightFactor(plan, eq);
      final rule = restRules[ex.group]!;
      list.add(PlannedExercise(
        exerciseId: ex.id,
        equipmentType: eq,
        restSeconds: ex.compound ? rule.compoundRestSec : rule.isolationRestSec,
        note: '기록 복원',
        sets: [
          for (final s in x.sets)
            SetEntry(
              targetReps: s.reps,
              targetWeight: f == 0 ? s.weight : s.weight / f,
              doneReps: s.reps,
              doneWeight: f == 0 ? s.weight : s.weight / f,
              level: s.level,
              doneLevel: s.level,
              completed: true,
            ),
        ],
      ));
    }
    plan.exercises
      ..clear()
      ..addAll(list);
    plan.skipped = false;
    plan.finishedAt = null;
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(list);
    await finishDay(plan, rpe: rc.rpe);
    // 완료 시각·마지막 수행일은 그 날짜로.
    if (d.isBefore(today)) {
      plan.finishedAt = DateTime(d.year, d.month, d.day, 21);
      plan.endedAt = null;
      for (final x in list) {
        final pr = progress[x.exerciseId];
        if (pr != null && (pr.lastPerformed == null || pr.lastPerformed!.isAfter(plan.finishedAt!))) {
          pr.lastPerformed = plan.finishedAt;
        }
      }
    }
    _data.deleted.remove('${plan.userId}|${dateKey(d)}');
    await _save();
    if (u.restMode == 'shift') await rebalanceAround(d);
    return plan;
  }

  /// 휴식으로 바뀐 지난 날을 '계획대로 운동함'으로 되돌린다(기록을 못 했거나 휴식 처리된 경우).
  /// 모든 세트를 처방대로 한 것으로 체크하고 완료 처리한다. 이후 세부 기록은 '다시 열기'로 고칠 수 있다.
  Future<void> markDoneAsPlanned(DayPlan plan) async {
    final u = currentUser;
    if (u == null || plan.isFinished || plan.isRest || plan.exercises.isEmpty) return;
    plan.skipped = false;
    for (final pe in plan.exercises) {
      if (pe.skipMine) continue;
      for (final s in pe.sets) {
        s.completed = true;
      }
    }
    await finishDay(plan);
    // 완료 시각은 그 날짜로(지금 시각이면 기록이 오늘로 보일 수 있다).
    final d = dateOnly(plan.date);
    if (d.isBefore(today)) {
      plan.finishedAt = DateTime(d.year, d.month, d.day, 21);
      plan.endedAt = null;
    }
    await _save();
    if (u.restMode == 'shift') await rebalanceAround(d);
  }

  /// 그날의 부위를 바꾸고 루틴을 다시 뽑는다. [shiftFollowing]이면 이후 미완료 날짜를
  /// 이 날 기준으로 다시 배치한다(플래너가 이 날의 제목을 보고 분할 순서를 이어감).
  Future<void> changeDayFocus(
    DateTime date,
    List<MuscleGroup> groups, {
    String? title,
    bool shiftFollowing = true,
    bool keepAutoCardio = false,
  }) async {
    final u = currentUser;
    if (u == null || groups.isEmpty) return;
    final d = dateOnly(date);
    final existing = planOn(d);
    if (existing != null && existing.isFinished) return;
    // 각성모드: 부위는 못 바꾼다(헬스장을 골라 같은 부위로 다시 짜는 건 괜찮음).
    if (existing != null && !existing.isRest && !_sameGroups(existing.focus, groups) && _awakenBlocks(d, '부위를 바꿀')) return;

    // 부위를 '추가'만 했으면(예: 전신에 유산소 추가) 짜 둔 루틴(파트너와 맞춘 것 포함)은 그대로 두고
    // 새 부위 운동만 뒤에 붙인다. 통째로 다시 만드는 건 부위를 빼거나 바꿨을 때만.
    final added = existing == null ? const <MuscleGroup>[] : groups.where((g) => !existing.focus.contains(g)).toList();
    if (existing != null &&
        !existing.isRest &&
        existing.exercises.isNotEmpty &&
        added.isNotEmpty &&
        existing.focus.every(groups.contains)) {
      _markCustom(existing);
      final have = {for (final e in existing.exercises) e.exerciseId};
      final extra = SessionGenerator(SessionRequest(
        groups: added,
        available: availableFor(existing),
        progress: progress,
        profile: u,
        minutesBudget: max(20, (u.sessionMinutes * u.volumeBias).round() - existing.estimatedMinutes),
        now: d,
        equipmentMax: maxForPlan(existing),
        equipmentStep: stepForPlan(existing),
        machines: machinesForPlan(existing),
        machineLastUsed: machineLastUsed,
        seed: d.millisecondsSinceEpoch ~/ 86400000 + groups.length,
        avoidIds: {..._neighborIds(d), ...have},
      )).generate().where((e) => !e.warmup && !have.contains(e.exerciseId)).toList();
      existing.exercises.addAll(extra);
      existing.focus
        ..clear()
        ..addAll(groups);
      existing.title = '${title ?? focusTitle(groups)}${existing.partnerName != null ? ' · ${existing.partnerName}와 함께' : ''}';
      existing.estimatedMinutes = SessionGenerator.estimateMinutes(existing.exercises);
      await _save();
      await resyncPartnerDay(existing);
      if (shiftFollowing) await rebalanceAround(d);
      return;
    }

    final exercises = SessionGenerator(SessionRequest(
      groups: groups,
      available: availableFor(existing),
      progress: progress,
      profile: u,
      minutesBudget: (u.sessionMinutes * u.volumeBias).round(),
      now: d,
      equipmentMax: maxForPlan(existing),
      equipmentStep: stepForPlan(existing),
      machines: machinesForPlan(existing),
      machineLastUsed: machineLastUsed,
      seed: d.millisecondsSinceEpoch ~/ 86400000 + groups.length,
      pinned: [for (final e in existing?.exercises ?? const <PlannedExercise>[]) if (e.pinned) e],
      avoidIds: _neighborIds(d),
      // 부위를 직접 골랐으면 유산소도 고른 대로(빼면 자동 유산소도 안 붙임).
      cardioOverride: keepAutoCardio ? null : groups.contains(MuscleGroup.cardio),
    )).generate();
    final plan = DayPlan(
      id: existing?.id ?? newId(),
      userId: u.id,
      date: d,
      kind: DayKind.workout,
      focus: groups,
      exercises: exercises,
      estimatedMinutes: SessionGenerator.estimateMinutes(exercises),
      title: '${title ?? focusTitle(groups)}${existing?.partnerName != null ? ' · ${existing!.partnerName}와 함께' : ''}',
      partnerName: existing?.partnerName,
    );
    if (existing != null) _copyVenue(existing, plan);
    plan.custom = true;
    if (existing != null) _data.plans.remove(existing);
    _data.plans.add(plan);
    await _save();
    await resyncPartnerDay(plan);

    if (shiftFollowing && !_sameGroups(existing?.focus ?? const [], groups)) await rebalanceAround(d);
  }

  /// [d] 이후의 미완료 날짜를 다시 짠다. 플래너가 [d]까지의 계획을 이력으로 보고
  /// 분할 순서와 부위별 회복 시간을 이어가므로, 중간에 끼워 넣은 파트너 운동이나
  /// 바뀐 부위 뒤에서도 같은 부위가 연달아 오거나 빠지는 일이 없다.
  /// 파트너 운동일처럼 중간에 고정된 날이 생겼을 때, 그 앞뒤의 아직 하지 않은 날짜를
  /// 모두 다시 짠다. 오늘 이미 시작한 운동과 완료한 날, 파트너 날은 그대로 둔다.
  Future<void> rebalanceAround(DateTime d) async {
    final today = this.today;
    final todayPlan = planOn(today);
    final todayStarted = todayPlan != null && (todayPlan.isFinished || todayPlan.exercises.any((e) => e.anyCompleted));
    final from = todayStarted ? today.add(const Duration(days: 1)) : today;
    final open = myPlans.where((p) => !p.isFinished && !p.date.isBefore(from)).toList();
    if (open.isEmpty) return;
    final last = open.map((p) => p.date).reduce((a, b) => a.isAfter(b) ? a : b);
    final to = last.isAfter(d) ? last : d;
    await generatePlans(from: from, to: to, restDays: manualRestDays);
  }

  Future<void> rebalanceAfter(DateTime d) async {
    final future = myPlans.where((p) => p.date.isAfter(d) && !p.isFinished).toList();
    if (future.isEmpty) return;
    await generatePlans(
      from: d.add(const Duration(days: 1)),
      to: future.last.date,
      restDays: manualRestDays,
    );
  }

  // ───────── AI 코치 ─────────

  /// AI에게 그날 루틴을 짜게 한다(미리보기용 — 적용은 [applyAiPlan]).
  Future<AiPlan> aiPlanFor(DateTime date, {String? request}) async {
    final u = currentUser;
    if (u == null) throw AiCoachException('프로필이 없어요.');
    final d = dateOnly(date);
    final existing = planOn(d);
    final focus = (existing != null && !existing.isRest && existing.focus.isNotEmpty)
        ? existing.focus
        : (await regenerateDay(d))?.focus ?? const <MuscleGroup>[];
    if (focus.isEmpty) throw AiCoachException('그날 부위를 정할 수 없어요. 먼저 루틴을 생성하세요.');
    final recent = myPlans.where((p) => p.isFinished && !p.isRest && p.date.isBefore(d)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    PartnerProfile? partner;
    if (existing?.partnerName != null && cloudSignedIn) {
      final first = membersOf(existing).firstOrNull;
      if (first != null) {
        try {
          partner = await CloudSync.instance.fetchPartner(first.uid);
        } catch (_) {}
      }
    }
    final ctx = AiContext(
      profile: u,
      date: d,
      focus: focus,
      available: availableFor(existing),
      progress: progress,
      recent: recent.take(8).toList(),
      stats: Stats.summarize(myPlans, days: 28, now: d),
      condition: existing?.condition,
      loadFactor: existing?.loadFactor ?? 1.0,
      minutes: existing != null && existing.estimatedMinutes > 0 ? null : null,
      partner: partner,
      request: request,
    );
    if (aiRemaining('coach') <= 0) {
      throw AiCoachException('오늘 AI 코치 한도(${aiDailyLimit['coach']}회)를 다 썼어요. 내일 다시 쓸 수 있어요. 그동안은 자동 루틴·운동 교체를 써 주세요.');
    }
    final plan = await AiCoach.generate(ctx);
    await consumeAi('coach');
    return plan;
  }

  // ───────── AI 호출 한도(비용 상한) ─────────

  /// 하루 한도: AI 코치 5회, 사진 기록 AI 보충 8회.
  static const aiDailyLimit = {'coach': 5, 'photo': 8};

  String _aiKey(String kind) => '${dateKey(today)}|$kind';

  int aiRemaining(String kind) {
    final u = currentUser;
    if (u == null) return 0;
    return (aiDailyLimit[kind] ?? 0) - (u.aiUsage[_aiKey(kind)] ?? 0);
  }

  Future<void> consumeAi(String kind) async {
    final u = currentUser;
    if (u == null) return;
    final k = _aiKey(kind);
    u.aiUsage[k] = (u.aiUsage[k] ?? 0) + 1;
    // 7일 지난 기록은 정리
    final cutoff = dateKey(today.subtract(const Duration(days: 7)));
    u.aiUsage.removeWhere((key, _) => key.split('|').first.compareTo(cutoff) < 0);
    await _save();
  }

  Future<DayPlan?> applyAiPlan(DateTime date, AiPlan ai) async {
    final u = currentUser;
    if (u == null) return null;
    final d = dateOnly(date);
    final existing = planOn(d);
    if (existing != null && existing.isFinished) return existing;
    final plan = DayPlan(
      id: existing?.id ?? newId(),
      userId: u.id,
      date: d,
      kind: DayKind.workout,
      focus: ai.focus,
      exercises: ai.exercises,
      estimatedMinutes: SessionGenerator.estimateMinutes(ai.exercises),
      intensityFactor: existing?.intensityFactor ?? 1.0,
      loadFactor: existing?.loadFactor ?? 1.0,
      condition: existing?.condition,
      title: '${ai.title} ✨',
      members: List.of(existing?.members ?? const <GroupMember>[]),
      memberWeights: {...?existing?.memberWeights},
      partnerName: existing?.partnerName,
      partnerWeights: {
        if (existing != null)
          for (final e in existing.partnerWeights.entries)
            if (ai.exercises.any((x) => x.exerciseId == e.key)) e.key: e.value,
      },
    );
    if (existing != null) _copyVenue(existing, plan);
    plan.custom = true;
    if (existing != null) _data.plans.remove(existing);
    _data.plans.add(plan);
    await _save();
    await resyncPartnerDay(plan);
    await _rebalanceIfFocusChanged(plan, existing?.isRest == false ? existing!.focus : const []);
    return plan;
  }

  /// 하루만 다시 생성(기구 변경 등 반영).
  /// 하루 루틴 다시 짜기. 파트너 운동일이면 파트너와 다시 맞춘 루틴으로(파트너 유지),
  /// 아니면 그 날 헬스장([gymId] 또는 기존 지정) 기구로 짠다.
  /// 파트너 날을 다시 만들었을 때의 결과 문구(화면 알림용).
  String? lastRegenMessage;

  Future<DayPlan?> regenerateDay(DateTime date, {String? gymId}) async {
    final u = currentUser;
    if (u == null) return null;
    final d = dateOnly(date);
    final existing = planOn(d);
    if (existing != null && existing.isFinished) return existing;
    // 각성모드: 다시 생성은 막고, 헬스장만 골라 그 기구로 맞추는 건 허용.
    if (existing != null && !existing.isRest && gymId == null && _awakenBlocks(d, '루틴을 다시 만들')) return existing;
    if (existing != null && existing.partnerName != null) {
      final people = membersOf(existing);
      if (people.isNotEmpty && cloudSignedIn) {
        lastRegenMessage = await generateGroupSession(d, people, venue: venueOf(existing));
        return planOn(d);
      }
      lastRegenMessage = '파트너 정보를 지금 받을 수 없어(로그인·네트워크) 같은 부위로만 다시 만들었어요.';
      // 파트너 정보를 지금 못 쓰면(오프라인 등) 파트너 날은 그대로 두고 같은 부위로만 다시 짠다.
      await changeDayFocus(d, List.of(existing.focus), title: (existing.title ?? '').split(' · ').first, shiftFollowing: false, keepAutoCardio: !existing.custom);
      return planOn(d);
    }
    final gym = gymById(gymId ?? (existing == null ? null : _ownGymIdOf(existing)));
    final pinned = [for (final e in existing?.exercises ?? const <PlannedExercise>[]) if (e.pinned) e];
    final rest = manualRestDays..remove(dateKey(d));
    final history = myPlans.where((p) => dateKey(p.date) != dateKey(d)).toList();
    final gen = Planner(PlannerInput(
      profile: u,
      from: d,
      to: d,
      restDays: rest,
      available: availableEquipment,
      progress: progress,
      history: history,
      newId: newId,
      equipmentMax: maxForGym(gym ?? activeGym),
      equipmentStep: stepForGym(gym ?? activeGym),
      machines: machinesForGym(gym ?? activeGym),
      machineLastUsed: machineLastUsed,
      dayAvailable: {if (gym != null) dateKey(d): gym.availableTypes},
      dayGym: {if (gym != null) dateKey(d): gym.id},
      dayPinned: {if (pinned.isNotEmpty) dateKey(d): pinned},
    )).build();
    if (existing != null) _data.plans.remove(existing);
    if (gymId != null) {
      for (final p in gen) {
        p.gymConfirmed = true;
      }
    }
    _data.plans.addAll(gen);
    await _save();
    return gen.firstOrNull;
  }

  Future<void> deletePlansFrom(DateTime from) async {
    final u = currentUser;
    if (u == null) return;
    final f = dateOnly(from);
    if (awakening) {
      _notice('🔥 각성모드: 기간이 끝날 때까지 루틴을 지울 수 없어요.');
      return;
    }
    // 파트너와 약속한 날은 지우지 않는다(파트너 해제는 그 날에서 따로).
    _data.plans.removeWhere(
        (p) => p.userId == u.id && !p.date.isBefore(f) && !p.isFinished && p.partnerName == null);
    await _save();
  }

  // ───────── 운동 수행 ─────────

  /// 세트 체크로 저절로 시작된 날(이 기기에서 방금). 잘못 눌러 다 풀면 시작도 취소한다.
  final Map<String, DateTime> _autoStarted = {};

  Future<void> toggleSet(DayPlan plan, PlannedExercise ex, int setIndex) async {
    final s = ex.sets[setIndex];
    s.completed = !s.completed;
    final key = _unstartKey(plan);
    if (s.completed) {
      if (plan.startedAt == null) {
        plan.startedAt = DateTime.now();
        _autoStarted[key] = plan.startedAt!;
      }
    } else if (!plan.exercises.any((e) => e.anyCompleted)) {
      // 체크를 다 풀었다: 다른 기기·클라우드에 이미 올라간 '체크된' 복사본이 되살아나지 않게 표시.
      // (체크 때문에 저절로 시작된 거면 시작도 취소)
      if (plan.startedAt == null || plan.startedAt == _autoStarted[key]) {
        plan.startedAt = null;
        _autoStarted.remove(key);
        _data.deleted[key] = DateTime.now();
      }
    }
    await _save();
  }

  Future<void> updateSet(DayPlan plan, PlannedExercise ex, int setIndex,
      {int? reps, double? weight, int? level, int? speed, bool? completed}) async {
    final s = ex.sets[setIndex];
    if (speed != null) s.doneSpeed = speed;
    if (reps != null) s.doneReps = reps;
    if (weight != null) s.doneWeight = weight;
    if (level != null) s.doneLevel = level;
    if (completed != null) s.completed = completed;
    if (completed == true && plan.startedAt == null) plan.startedAt = DateTime.now();
    // 유산소 시간을 바꾸면 예상 시간도 다시.
    if (reps != null && exerciseById(ex.exerciseId)?.loadType == LoadType.cardio) {
      plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    }
    await _save();
  }

  /// 세트 추천 '적용': [from]번째부터 아직 안 한 세트들의 무게·횟수를 바꾼다(처방은 그대로, 실제 수행값으로).
  Future<void> applyToRemainingSets(DayPlan plan, PlannedExercise ex, int from, {required double weight, required int reps}) async {
    for (var i = from; i < ex.sets.length; i++) {
      final s = ex.sets[i];
      if (s.completed) continue;
      s.doneWeight = weight == s.targetWeight ? null : weight;
      s.doneReps = reps == s.targetReps ? null : reps;
    }
    await _save();
  }

  /// '운동 시작': 시작 시각을 기록한다(이미 시작했으면 유지).
  Future<void> startWorkout(DayPlan plan) async {
    if (plan.isFinished) return;
    plan.startedAt ??= DateTime.now();
    await _save();
  }

  /// 잘못 눌렀을 때: 시작 취소(세트 체크 전) 또는 시작 시각을 지금으로 재설정.
  Future<void> cancelWorkoutStart(DayPlan plan, {bool resetToNow = false, bool clearSets = false}) async {
    if (plan.isFinished) return;
    plan.startedAt = resetToNow ? DateTime.now() : null;
    plan.endedAt = null;
    if (!resetToNow) _data.deleted[_unstartKey(plan)] = DateTime.now();
    if (clearSets) {
      // 시작 취소: 체크한 세트도 안 한 걸로 되돌린다(직접 적은 값은 지움).
      for (final pe in plan.exercises) {
        for (final s in pe.sets) {
          s.completed = false;
          s.doneReps = null;
          s.doneWeight = null;
          s.doneLevel = null;
          s.doneSpeed = null;
        }
      }
    }
    await _save();
  }

  Future<void> addSet(DayPlan plan, PlannedExercise ex) async {
    _markCustom(plan);
    // 유산소는 구간 추가: 직전 구간 레벨에서 5분으로 시작(레벨·시간은 바꿔서 기록).
    final cardio = exerciseById(ex.exerciseId)?.loadType == LoadType.cardio;
    // 드랍세트가 있으면 그 앞(본 세트 끝)에 넣는다.
    final at = ex.sets.length - ex.drops;
    final base = ex.sets[max(0, at - 1)];
    ex.sets.insert(at, SetEntry(
        targetReps: cardio ? 5 : base.targetReps, targetWeight: base.targetWeight, level: base.effectiveLevel ?? base.level, speed: base.effectiveSpeed, extra: true));
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 마지막 세트 뒤에 드랍세트 한 단계를 붙인다: 직전 세트 무게의 약 75%(기구 눈금), 같은 횟수.
  Future<void> addDropSet(DayPlan plan, PlannedExercise pe) async {
    final ex = exerciseById(pe.exerciseId);
    if (ex == null || pe.sets.isEmpty || ex.loadType == LoadType.cardio || ex.loadType == LoadType.bodyweight) return;
    _markCustom(plan);
    final last = pe.sets.last;
    final step = stepForPlan(plan)[pe.equipmentType] ?? ex.loadType.increment;
    final w0 = last.effectiveWeight;
    var w = ((w0 * 0.75) / step).floor() * step;
    if (w >= w0) w = w0 - step;
    pe.sets.add(SetEntry(targetReps: last.targetReps, targetWeight: max(step, w), extra: true));
    pe.drops++;
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 드랍세트를 모두 뺀다.
  Future<void> removeDropSets(DayPlan plan, PlannedExercise pe) async {
    if (pe.drops <= 0) return;
    _markCustom(plan);
    final keep = max(1, pe.sets.length - pe.drops);
    pe.sets.removeRange(keep, pe.sets.length);
    pe.drops = 0;
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 마지막 세트를 뺀다(최소 1세트).
  Future<void> removeSet(DayPlan plan, PlannedExercise ex) async {
    if (_awakenBlocks(plan.date, '세트를 뺄')) return;
    _markCustom(plan);
    if (ex.sets.length <= 1) return;
    if (ex.drops > 0) ex.drops--;
    ex.sets.removeLast();
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 운동 선호도 조정(-5~5).
  static void _bumpPref(UserProfile u, String id, double d) {
    final v = ((u.exercisePref[id] ?? 0) + d).clamp(-5.0, 5.0);
    if (v.abs() < 0.01) {
      u.exercisePref.remove(id);
    } else {
      u.exercisePref[id] = v;
    }
  }

  /// 교체·삭제로 배운 운동 선호도 초기화.
  Future<void> resetExercisePref() async {
    final u = currentUser;
    if (u == null) return;
    u.exercisePref.clear();
    await _save();
  }

  Future<void> removeExercise(DayPlan plan, PlannedExercise ex) async {
    if (_awakenBlocks(plan.date, '운동을 뺄')) return;
    _markCustom(plan);
    final u = currentUser;
    // 아직 하지 않은 본 운동을 지우면 그 운동은 조금 덜 넣는다.
    if (u != null && plan.userId == u.id && !ex.warmup && !ex.anyCompleted) _bumpPref(u, ex.exerciseId, -0.5);
    plan.exercises.remove(ex);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 한눈에 보기: [g] 부위 운동을 하나 골라 추가(그 헬스장 기구로 할 수 있고 오늘 루틴에 없는 것).
  /// [sub]를 주면 그 세부 부위(예: '아랫가슴', '체력 증진')를 겨냥한 운동을 먼저 고른다. 고를 게 없으면 null.
  Future<Exercise?> addForGroup(DayPlan plan, MuscleGroup g, {String? sub}) async {
    final u = currentUser;
    if (u == null || plan.isFinished) return null;
    final available = availableFor(plan);
    final inPlan = {for (final p in plan.exercises) p.exerciseId};
    final near = {for (final id in inPlan) ...familySiblings(id)};
    final covered = tallyPlan(plan)[g]?.subs.keys.toSet() ?? const <String>{};
    final rng = Random();
    Exercise? best;
    var bestScore = -1e9;
    for (final ex in exerciseCatalog) {
      final isCardio = ex.loadType == LoadType.cardio;
      if (g == MuscleGroup.cardio ? !isCardio : (isCardio || ex.group != g)) continue;
      if (ex.activity || ex.warmupOnly || !ex.canDoWith(available) || excludedByInjury(ex, u.injuries)) continue;
      if (inPlan.contains(ex.id)) continue;
      final subs = subsOf(ex, g);
      final pref = u.exercisePref[ex.id] ?? 0;
      var score = pref * 1.5 + ex.priority * 0.3 + rng.nextDouble();
      if (sub != null) score += subs.contains(sub) ? 4 : -2;
      if (subs.any((x) => !covered.contains(x))) score += 1;
      if (near.contains(ex.id)) score -= 1.5;
      if (ex.niche && pref <= 0) score -= 2;
      if (ex.refLift == RefLift.bodyweight && g.isMajor) score -= 1;
      if (score > bestScore) {
        bestScore = score;
        best = ex;
      }
    }
    if (best == null) return null;
    await addExercise(plan, best);
    return best;
  }

  /// 한눈에 보기: [g] 부위에서 아직 안 한 운동 하나를 뺀다(뒤에서부터). 뺄 게 없으면 false.
  Future<bool> removeForGroup(DayPlan plan, MuscleGroup g) async {
    if (plan.isFinished) return false;
    if (_awakenBlocks(plan.date, '운동을 뺄')) return false;
    for (final p in plan.exercises.reversed.toList()) {
      if (!countsInOverview(p) || p.anyCompleted) continue;
      final ex = exerciseById(p.exerciseId);
      final pg = ex?.loadType == LoadType.cardio ? MuscleGroup.cardio : p.effectiveGroup;
      if (pg != g) continue;
      await removeExercise(plan, p);
      return true;
    }
    return false;
  }

  /// 운동을 하루 계획에 추가. 파트너 날에 [personal]이면 나만 하고 파트너에게 보내지 않는다.
  /// 워밍업 하나 더: 그 날 부위 중 아직 워밍업이 없는 부위부터, 그 부위 활성화 운동을 가볍게 2세트.
  Future<Exercise?> addWarmup(DayPlan plan) async {
    final u = currentUser;
    if (u == null || plan.isFinished) return null;
    final available = availableFor(plan);
    final inPlan = {for (final p in plan.exercises) p.exerciseId};
    final groups = tallyPlan(plan).values.where((t) => t.exercises > 0 && t.group != MuscleGroup.cardio).map((t) => t.group).toList();
    if (groups.isEmpty) groups.addAll(plan.focus.where((g) => g != MuscleGroup.cardio));
    final warmed = {
      for (final p in plan.exercises)
        if (p.warmup)
          for (final e in warmupByGroup.entries)
            if (e.value.contains(p.exerciseId)) e.key,
    };
    final order = [...groups.where((g) => !warmed.contains(g)), ...groups.where(warmed.contains)];
    Exercise? pick;
    for (final g in order) {
      for (final id in [...u.warmupByGroupIds[g.name] ?? const <String>[], ...warmupByGroup[g] ?? const <String>[]]) {
        final ex = exerciseById(id);
        if (ex == null || inPlan.contains(id) || !ex.canDoWith(available) || excludedByInjury(ex, u.injuries)) continue;
        pick = ex;
        break;
      }
      if (pick != null) break;
    }
    if (pick == null) {
      final s = exerciseById('dyn_stretch');
      if (s != null && !inPlan.contains(s.id) && s.canDoWith(available)) pick = s;
    }
    if (pick == null) return null;
    final gen = SessionGenerator(SessionRequest(
      groups: [pick.group],
      available: {...available, ...pick.equipment},
      progress: progress,
      profile: u,
      minutesBudget: 120,
      equipmentMax: maxForPlan(plan),
      equipmentStep: stepForPlan(plan),
      machines: machinesForPlan(plan),
      machineLastUsed: machineLastUsed,
    ));
    final w = gen.planWarmup(pick);
    _markCustom(plan);
    final last = plan.exercises.lastIndexWhere((p) => p.warmup);
    final firstMain = plan.exercises.indexWhere((p) => !p.warmup && SessionGenerator.sectionOf(p) == SessionGenerator.sectionOf(PlannedExercise(exerciseId: 'bb_bench', equipmentType: EquipmentType.barbell, restSeconds: 0, sets: const [])));
    plan.exercises.insert(last >= 0 ? last + 1 : (firstMain >= 0 ? firstMain : 0), w);
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
    return pick;
  }

  /// 워밍업 하나 빼기(안 한 것 중 마지막). 뺐으면 true.
  Future<bool> removeWarmup(DayPlan plan) async {
    if (plan.isFinished) return false;
    if (_awakenBlocks(plan.date, '운동을 뺄')) return false;
    final i = plan.exercises.lastIndexWhere((p) => p.warmup && !p.anyCompleted);
    if (i < 0) return false;
    _markCustom(plan);
    plan.exercises.removeAt(i);
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
    return true;
  }

  Future<PlannedExercise?> addExercise(DayPlan plan, Exercise ex, {bool personal = false, EquipmentType? equipment}) async {
    final u = currentUser;
    if (u == null || plan.isFinished) return null;
    final base = _planSingle(ex, u, plan, equipment);
    _markCustom(plan);
    _bumpPref(u, ex.id, 0.5);
    final planned = PlannedExercise(
      exerciseId: base.exerciseId,
      equipmentType: base.equipmentType,
      restSeconds: base.restSeconds,
      sets: base.sets,
      note: [personal ? '개인 추가 · 파트너에게 안 보냄' : '직접 추가', ?RegExp(r'처음 하는 운동|마지막 수행 \d+일 전').firstMatch(base.note ?? '')?.group(0)].join(' · '),
      personal: personal,
      machine: base.machine,
      oneSide: base.oneSide,
    )
      ..grip = base.grip
      ..gearPct = base.gearPct;
    // 같은 구역(웨이트/복근/유산소)의 마지막 뒤에 넣는다.
    final sec = SessionGenerator.sectionOf(planned);
    final idx = plan.exercises.lastIndexWhere((p) => SessionGenerator.sectionOf(p) == sec);
    plan.exercises.insert(idx < 0 ? plan.exercises.length : idx + 1, planned);
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    if (!personal) await resyncPartnerDay(plan);
    return planned;
  }

  /// 워치·러닝 앱 기록(사진 인식)을 그날 유산소 운동에 넣는다. [target]이 없으면 새로 추가.
  /// [minutes]가 0보다 크면 그 시간으로 1세트를 완료 처리한다.
  Future<PlannedExercise?> recordCardio(DayPlan plan, Exercise ex, int minutes, CardioStats stats, {PlannedExercise? target}) async {
    var pe = target;
    if (pe == null) {
      final wasFinished = plan.isFinished;
      if (wasFinished) plan.finishedAt = null;
      pe = await addExercise(plan, ex);
      if (pe == null) return null;
    } else {
      _markCustom(plan);
    }
    if (minutes > 0) {
      final level = pe.sets.isEmpty ? null : pe.sets.first.level;
      pe.sets
        ..clear()
        ..add(SetEntry(targetReps: minutes, targetWeight: 0, doneReps: minutes, doneWeight: 0, completed: true, level: level, doneLevel: level));
    }
    pe.cardio = stats;
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    if (!pe.personal) await resyncPartnerDay(plan);
    return pe;
  }

  /// 운동 순서를 [delta]만큼 이동(-1 위로, +1 아래로).
  /// 슈퍼세트에서 [pe] 바로 다음에 붙는 운동(나만 빼기·워밍업 제외). 없으면 null.
  PlannedExercise? supersetNextCandidate(DayPlan plan, PlannedExercise pe) {
    final i = plan.exercises.indexOf(pe);
    if (i < 0 || pe.skipMine || i + 1 >= plan.exercises.length) return null;
    final n = plan.exercises[i + 1];
    // 워밍업끼리, 본 운동끼리만 묶는다(워밍업 두 개를 번갈아 하는 것도 가능).
    if (n.warmup != pe.warmup || n.skipMine) return null;
    if (pe.warmup && (stretchIds.contains(pe.exerciseId) || stretchIds.contains(n.exerciseId))) return null;
    if (exerciseById(n.exerciseId)?.loadType == LoadType.cardio || exerciseById(pe.exerciseId)?.loadType == LoadType.cardio) return null;
    return n;
  }

  /// 같은 슈퍼세트 묶음의 운동들(순서대로). 묶이지 않았으면 [pe] 하나.
  List<PlannedExercise> supersetOf(DayPlan plan, PlannedExercise pe) {
    final id = pe.superset;
    if (id == null) return [pe];
    final i = plan.exercises.indexOf(pe);
    if (i < 0) return [pe];
    var a = i, b = i;
    while (a > 0 && plan.exercises[a - 1].superset == id) {
      a--;
    }
    while (b + 1 < plan.exercises.length && plan.exercises[b + 1].superset == id) {
      b++;
    }
    return plan.exercises.sublist(a, b + 1);
  }

  /// [pe]와 바로 다음 운동을 슈퍼세트로 묶는다(이미 묶음이면 거기에 이어 붙임).
  Future<void> linkSuperset(DayPlan plan, PlannedExercise pe) async {
    final n = supersetNextCandidate(plan, pe);
    if (n == null) return;
    final id = pe.superset ?? n.superset ?? newId();
    final old = n.superset;
    if (old != null && old != id) {
      for (final e in plan.exercises) {
        if (e.superset == old) e.superset = id;
      }
    }
    pe.superset = id;
    n.superset = id;
    _markCustom(plan);
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// [pe]를 슈퍼세트에서 뺀다(둘만 묶였으면 묶음이 풀림).
  Future<void> unlinkSuperset(DayPlan plan, PlannedExercise pe) async {
    if (pe.superset == null) return;
    final group = supersetOf(plan, pe);
    final i = group.indexOf(pe);
    pe.superset = null;
    // 가운데를 빼면 앞뒤가 따로 묶음이 되게 뒤쪽은 새 id.
    if (i > 0 && i < group.length - 1) {
      final id = newId();
      for (final e in group.sublist(i + 1)) {
        e.superset = id;
      }
    }
    _cleanSupersets();
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 예전 기록에서 운동별로 어느 기구로 몇 번 했는지 채운다(처음 한 번, 기록이 아직 없을 때만).
  void _backfillMachineUses() {
    for (final entry in _data.progress.entries) {
      final progs = entry.value;
      if (progs.values.any((p) => p.machineUses.isNotEmpty)) continue;
      for (final p in _data.plans) {
        if (p.userId != entry.key || !p.isFinished) continue;
        for (final pe in p.exercises) {
          final m = pe.machine;
          if (m == null || pe.warmup || !pe.anyCompleted) continue;
          final pr = progs[pe.exerciseId];
          if (pr == null) continue;
          pr.machineUses[m] = (pr.machineUses[m] ?? 0) + 1;
        }
      }
    }
  }

  /// 순서를 바꾸거나 빼서 혼자 남은 슈퍼세트 표시는 지운다.
  void _cleanSupersets() {
    for (final p in _data.plans) {
      final xs = p.exercises;
      for (var i = 0; i < xs.length; i++) {
        final id = xs[i].superset;
        if (id == null) continue;
        final prev = i > 0 && xs[i - 1].superset == id;
        final next = i + 1 < xs.length && xs[i + 1].superset == id;
        if (!prev && !next) xs[i].superset = null;
      }
    }
  }

  Future<void> moveExercise(DayPlan plan, PlannedExercise ex, int delta) async {
    _markCustom(plan);
    plan.ordered = true;
    final i = plan.exercises.indexOf(ex);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= plan.exercises.length) return;
    plan.exercises.removeAt(i);
    plan.exercises.insert(j, ex);
    _learnOrder(plan);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 드래그로 순서 변경(onReorderItem: newIndex는 제거 후 기준).
  Future<void> reorderExercise(DayPlan plan, int oldIndex, int newIndex) async {
    _markCustom(plan);
    plan.ordered = true;
    if (oldIndex < 0 || oldIndex >= plan.exercises.length) return;
    final ex = plan.exercises.removeAt(oldIndex);
    plan.exercises.insert(newIndex.clamp(0, plan.exercises.length), ex);
    _learnOrder(plan);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 화면에 보이는(나만 빼기 안 한) 운동들의 새 순서를 반영. 뺀 운동은 원래 자리를 그대로 둔다.
  Future<void> reorderActive(DayPlan plan, List<PlannedExercise> active) async {
    _markCustom(plan);
    plan.ordered = true;
    var k = 0;
    for (var i = 0; i < plan.exercises.length && k < active.length; i++) {
      if (!plan.exercises[i].skipMine) plan.exercises[i] = active[k++];
    }
    _learnOrder(plan);
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 사용자가 직접 바꾼 순서를 학습: 웨이트 구역(상체/하체) 안에서 각 운동의 상대 위치(0~1)와
  /// 부위별 평균 위치를 저장한다. 생성기가 다음 루틴을 짤 때 이 순위를 우선한다.
  void _learnOrder(DayPlan plan) {
    final u = currentUser;
    if (u == null) return;
    for (final sec in ['upper', 'lower']) {
      final list = plan.exercises.where((e) => SessionGenerator.sectionOf(e) == sec).toList();
      if (list.length < 2) continue;
      final byGroup = <String, List<double>>{};
      for (var i = 0; i < list.length; i++) {
        final r = i / (list.length - 1);
        u.exerciseRank[list[i].exerciseId] = r;
        final g = exerciseById(list[i].exerciseId)?.group.name ?? '';
        (byGroup[g] ??= []).add(r);
      }
      for (final e in byGroup.entries) {
        u.groupRank[e.key] = e.value.reduce((a, b) => a + b) / e.value.length;
      }
    }
  }

  /// 오늘 이전인데 손도 안 댄 운동일은 '휴식'(쉬기로 한 날)로 표시한다.
  /// 설정이 '뒤로 밀기'면 그만큼 이후 루틴을 다시 맞춘다. 앱을 열 때·돌아올 때 확인.
  Future<void> catchUpMissed() async {
    final u = currentUser;
    if (u == null) return;
    // 예전에 만든·받은 루틴도 구역 순서(스트레칭 맨 앞, 워밍업은 웨이트 바로 앞)로 맞춘다.
    var sorted = _dedupeDays();
    for (final p in myPlans) {
      // 직접 순서를 바꾼 날은 그대로 둔다.
      if (p.ordered || p.isFinished || p.date.isBefore(today) || p.exercises.length < 2 || p.exercises.any((e) => e.anyCompleted)) continue;
      final next = SessionGenerator.sortSections(p.exercises, u.sectionOrder);
      var same = true;
      for (var i = 0; i < next.length; i++) {
        if (!identical(next[i], p.exercises[i])) same = false;
      }
      if (same) continue;
      p.exercises
        ..clear()
        ..addAll(next);
      sorted = true;
    }
    if (sorted) {
      await _save();
      notifyListeners();
    }
    // 클라우드 기록을 받기 전엔 하지 않는다(다른 기기에서 한 운동을 '안 함'으로 오해하지 않게).
    if (!_initialSyncDone) return;
    final t = today;
    // 하루 여유: 어제 운동은 오늘 늦게 기록할 수도 있으니 그저께 이전만 '휴식'으로 본다.
    final cutoff = t.subtract(const Duration(days: 1));
    var changed = false;
    for (final p in myPlans) {
      if (!p.date.isBefore(cutoff) || p.isRest || p.isFinished || p.skipped) continue;
      if (p.startedAt != null || p.exercises.any((e) => e.anyCompleted)) continue;
      p.skipped = true;
      changed = true;
    }
    if (!changed) return;
    await _save();
    if (u.restMode == 'shift') await rebalanceAround(t);
  }

  /// 그 날 앞뒤 운동 id(교체 추천에서 연일 겹치지 않게).
  Set<String> recentExerciseIds(DateTime d) => _neighborIds(d);

  /// 직전 운동일 2회 + 다음 운동일의 운동 id(쉬는 날을 건너뛰고 "운동한 날끼리" 같은 운동이 연달아 오지 않게).
  Set<String> _neighborIds(DateTime d) {
    final mine = myPlans.where((p) => !p.isRest && !p.skipped && p.exercises.isNotEmpty).toList()..sort((a, b) => a.date.compareTo(b.date));
    final before = mine.where((p) => p.date.isBefore(d)).toList();
    final after = mine.where((p) => p.date.isAfter(d)).toList();
    final near = [
      ...before.reversed.take(2),
      ...after.take(1),
    ];
    return {
      for (final p in near)
        for (final e in p.exercises)
          if (!e.warmup) e.exerciseId,
    };
  }

  /// 좌우 독립 머신: 한쪽씩 하기 / 양쪽 같이.
  Future<void> toggleOneSide(DayPlan plan, PlannedExercise pe) async {
    pe.oneSide = !pe.oneSide;
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
  }

  /// 📌 고정 / 해제. 고정한 운동은 루틴을 다시 짜도 남는다.
  Future<void> togglePin(DayPlan plan, PlannedExercise pe) async {
    pe.pinned = !pe.pinned;
    if (pe.pinned) plan.custom = true;
    await _save();
  }

  /// 파트너 날에 나만 이 운동을 빼거나 다시 넣는다(파트너 루틴은 그대로).
  Future<void> toggleSkipMine(DayPlan plan, PlannedExercise pe) async {
    if (!pe.skipMine && _awakenBlocks(plan.date, '운동을 뺄')) return;
    pe.skipMine = !pe.skipMine;
    plan.custom = true;
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    await _save();
  }

  /// 운동을 이미 시작했는지(시작 버튼 또는 세트 체크).
  bool isStarted(DayPlan? p) => p != null && (p.isStarted || p.exercises.any((e) => e.anyCompleted));

  /// 직접 손본 날로 표시(이후 자동 재배치 때 그대로 두고 기준으로 삼는다).
  void _markCustom(DayPlan plan) {
    plan.custom = true;
  }

  /// 부위가 바뀐 날이 있으면 앞뒤 미완료 날짜를 바로 다시 맞춘다.
  Future<void> _rebalanceIfFocusChanged(DayPlan plan, List<MuscleGroup> before) async {
    if (!_sameGroups(before, plan.focus)) await rebalanceAround(plan.date);
  }

  /// 학습한 정렬 초기화(다시 기본 효율 순서로).
  Future<void> resetOrderLearning() async {
    final u = currentUser;
    if (u == null) return;
    u.exerciseRank.clear();
    u.groupRank.clear();
    await _save();
  }

  /// 운동 하나를 다른 운동으로 교체(같은 부위, 보유 기구로 가능한 것 중 선택).
  /// 파트너 날: [mineOnly]면 나만 바꾸고(원래 운동은 '나만 빼기', 새 운동은 나만 하는 운동),
  /// 아니면 내 루틴을 바로 바꾸고 함께 하는 사람들에게 수락/거절을 묻는 제안을 보낸다.
  Future<void> swapExercise(DayPlan plan, PlannedExercise old, Exercise to, {bool mineOnly = false}) async {
    _markCustom(plan);
    final i = plan.exercises.indexOf(old);
    if (i < 0) return;
    final u = currentUser!;
    final gen = SessionGenerator(SessionRequest(
      groups: [to.group],
      available: {...availableFor(plan), ...to.equipment},
      progress: progress,
      profile: u,
      minutesBudget: 30,
      equipmentMax: maxForPlan(plan),
      equipmentStep: stepForPlan(plan),
      machines: machinesForPlan(plan),
      machineLastUsed: machineLastUsed,
    ));
    // 요청한 운동을 정확히 처방한다(예전엔 생성기가 고른 다른 운동이 들어가는 버그가 있었음).
    // 워밍업 칸이었으면 바꾼 운동도 워밍업(가볍게)으로.
    var next = old.warmup ? gen.planWarmup(to) : gen.planExercise(to);
    // 손잡이·기구만 바꾼 것처럼 같은 부위로 바꾸면, 직접 맞춘 세트 구성(세트 수·횟수·무게 흐름)과
    // 한쪽씩·고정은 그대로 두고 무게만 새 운동 기준으로 옮긴다.
    final fromEx = exerciseById(old.exerciseId);
    if (!old.warmup &&
        !old.anyCompleted &&
        fromEx != null &&
        fromEx.group == to.group &&
        fromEx.loadType != LoadType.cardio &&
        to.loadType != LoadType.cardio &&
        old.sets.isNotEmpty &&
        next.sets.isNotEmpty) {
      final oldTop = old.topSet.targetWeight;
      final newTop = next.topSet.targetWeight;
      final step = stepForPlan(plan)[next.equipmentType] ?? to.loadType.increment;
      next = next.copyWith(sets: [
        for (final s0 in old.sets)
          SetEntry(
            targetReps: s0.targetReps,
            targetWeight: newTop <= 0
                ? 0
                : oldTop > 0
                    ? max(step, LoadEstimator.roundTo(s0.targetWeight / oldTop * newTop, step))
                    : newTop,
            level: s0.level,
            speed: s0.speed,
            extra: s0.extra,
          ),
      ]);
    }
    next.oneSide = old.oneSide && canDoOneSide(to);
    next.pinned = old.pinned;
    // 본 운동을 바꿨으면 선호도 학습: 뺀 운동은 덜, 넣은 운동은 더 자주.
    if (!old.warmup && old.exerciseId != to.id) {
      _bumpPref(u, old.exerciseId, -1);
      _bumpPref(u, to.id, 1);
    }
    final shared = plan.partnerName != null && !old.personal && !old.warmup && membersOf(plan).isNotEmpty;
    if (shared && mineOnly) {
      old.skipMine = true;
      plan.exercises.insert(i + 1, next.copyWith(personal: true, note: '나만 바꾼 운동 · ${next.note ?? ''}'.trim()));
      plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
      await _save();
      return;
    }
    next.superset ??= old.superset;
    plan.exercises[i] = next;
    if (shared) {
      plan.jointAt = DateTime.now().toUtc();
      await _save();
      await _proposeSwap(plan, old.exerciseId, to.id);
      return;
    }
    await _save();
    await resyncPartnerDay(plan);
  }

  PlannedExercise _planSingle(Exercise ex, UserProfile u, [DayPlan? plan, EquipmentType? prefer]) {
    // [prefer]: 그 기구로(스미스로 스쿼트 등). 같은 운동의 다른 기구는 빼고 처방한다.
    final others = prefer == null ? const <EquipmentType>{} : {for (final t in ex.equipment) if (t != prefer) t};
    final gen = SessionGenerator(SessionRequest(
      groups: [ex.group],
      available: prefer == null ? {...availableFor(plan), ...ex.equipment} : {...availableFor(plan).difference(others), prefer},
      progress: progress,
      profile: u,
      minutesBudget: 120,
      equipmentMax: maxForPlan(plan),
      equipmentStep: stepForPlan(plan),
      machines: machinesForPlan(plan),
      machineLastUsed: machineLastUsed,
    ));
    return gen.planExercise(ex);
  }

  /// 운동·세트 수·횟수·순서·한쪽씩은 그대로 두고 무게만 지금 기준(기록·원판 한 칸·컨디션·술자리)으로 다시 맞춘다.
  /// 각성모드처럼 루틴을 바꿀 수 없을 때도 쓸 수 있다. 바뀐 운동 수.
  int _rebalance(DayPlan plan) {
    final u = currentUser;
    if (u == null || plan.isRest || plan.isFinished) return 0;
    final steps = stepForPlan(plan);
    final factor = (plan.loadFactor > 0 ? plan.loadFactor : 1.0) * (plan.alcLoad > 0 ? plan.alcLoad : 1.0);
    var changed = 0;
    for (var i = 0; i < plan.exercises.length; i++) {
      final pe = plan.exercises[i];
      if (pe.anyCompleted || pe.cardio != null || pe.sets.isEmpty) continue;
      final ex = exerciseById(pe.exerciseId);
      if (ex == null || ex.loadType == LoadType.cardio) continue;
      final oldTop = pe.topSet.targetWeight;
      if (oldTop <= 0) continue;
      final step = steps[pe.equipmentType] ?? ex.loadType.increment;
      double target;
      final mw = pe.machine == null ? null : progress[pe.exerciseId]?.machineWeights[pe.equipmentType.weightKey(pe.machine)];
      if (!pe.warmup && mw != null && mw > 0) {
        target = mw;
        // 주의 부위로 가볍게 처방한 운동은 그대로 가볍게.
        if ((pe.note ?? '').contains('주의 · 가볍게')) target = ex.scaleLoad(target, 0.6);
        // 장비로 올린 운동은 그대로 올려 둔다.
        if (pe.gearPct > 0) target = target * (100 + pe.gearPct) / 100;
      } else {
        final gen = SessionGenerator(SessionRequest(
          groups: [ex.group],
          available: {...availableFor(plan), ...ex.equipment},
          progress: progress,
          profile: u,
          minutesBudget: 120,
          intensityFactor: plan.intensityFactor > 0 ? plan.intensityFactor : 1.0,
          equipmentMax: maxForPlan(plan),
          equipmentStep: steps,
          machines: machinesForPlan(plan),
          machineLastUsed: machineLastUsed,
        ));
        final fresh = pe.warmup ? gen.planWarmup(ex) : gen.planExercise(ex);
        if (fresh.sets.isEmpty || fresh.equipmentType != pe.equipmentType) {
          target = oldTop;
        } else {
          target = fresh.topSet.targetWeight;
        }
      }
      if (target <= 0) continue;
      if (!pe.warmup) target = ex.scaleLoad(target, factor);
      // 루틴 만들 때 '회복 중인 근육'이라 90%로 낮춘 운동은 그대로 낮춰 둔다.
      if (!pe.warmup && (pe.note ?? '').contains('회복 중인 근육')) target = ex.scaleLoad(target, 0.9);
      final sets = [
        for (final s0 in pe.sets)
          SetEntry(
            targetReps: s0.targetReps,
            targetWeight: s0.targetWeight <= 0 ? s0.targetWeight : max(step, LoadEstimator.roundTo(s0.targetWeight / oldTop * target, step)),
            level: s0.level,
            speed: s0.speed,
            extra: s0.extra,
          ),
      ];
      var diff = false;
      for (var k = 0; k < sets.length; k++) {
        if ((sets[k].targetWeight - pe.sets[k].targetWeight).abs() > 0.001) diff = true;
      }
      if (!diff) continue;
      plan.exercises[i] = pe.copyWith(sets: sets);
      changed++;
    }
    return changed;
  }

  /// 손잡이 바꾸기. [exerciseId]가 지금 운동과 다르면 그 운동으로 바꾸고(무게도 그 기록으로), [grip]을 붙인다.
  Future<void> setGrip(DayPlan plan, PlannedExercise pe, String exerciseId, String? grip) async {
    var i = plan.exercises.indexOf(pe);
    if (i < 0) return;
    if (exerciseId != pe.exerciseId) {
      final to = exerciseById(exerciseId);
      if (to == null) return;
      await swapExercise(plan, pe, to);
    }
    if (i >= plan.exercises.length) return;
    // 손잡이 이름은 내 화면·기록용이라 파트너에게 다시 보내지 않는다.
    plan.exercises[i].grip = grip;
    _markCustom(plan);
    await _save();
  }

  /// 시작 전 이 운동을 할 수 있는 실제 기구 전부(종류 무관, 같은 기구는 한 번만).
  /// 케이블·멀티스테이션·랫풀다운처럼 종류가 달라도 한 목록에서 고른다.
  List<(EquipmentType, String)> gearChoices(DayPlan plan, PlannedExercise pe) {
    final ex = exerciseById(pe.exerciseId);
    if (ex == null) return const [];
    final avail = availableFor(plan);
    final by = machinesForPlan(plan);
    final own = by[pe.equipmentType] ?? const <String>[];
    final seen = <String>{};
    return [
      for (final t in {...ex.equipment, pe.equipmentType})
        if (t == pe.equipmentType || (avail.contains(t) && !_fallbackGear(ex, t, avail)))
          for (final m in by[t] ?? const <String>[])
            if ((t == pe.equipmentType || !own.contains(m)) && seen.add(m)) (t, m),
    ];
  }

  /// 케이블이 있으면 굳이 쓰지 않는 대체 기구(페이스 풀을 랫풀다운 머신으로).
  static bool _fallbackGear(Exercise ex, EquipmentType t, Set<EquipmentType> avail) =>
      ex.id == 'face_pull' && t == EquipmentType.latPulldown && avail.contains(EquipmentType.cableMachine);

  /// 이름 있는 기구가 없는 종류만 '도구'로 따로 고른다(맨몸 등).
  List<EquipmentType> toolChoices(DayPlan plan, PlannedExercise pe) {
    final ex = exerciseById(pe.exerciseId);
    if (ex == null) return const [];
    final avail = availableFor(plan);
    final by = machinesForPlan(plan);
    return [
      for (final t in ex.equipment)
        if (avail.contains(t) && (by[t] ?? const <String>[]).isEmpty && !_fallbackGear(ex, t, avail)) t,
    ];
  }

  /// 기구 고르기: 종류가 다르면 종류부터 바꾸고 그 기구로.
  Future<void> setGear(DayPlan plan, PlannedExercise pe, EquipmentType type, String machine) async {
    final i = plan.exercises.indexOf(pe);
    if (i < 0) return;
    if (type != pe.equipmentType) await setEquipmentType(plan, pe, type);
    await setMachine(plan, plan.exercises[i], machine);
  }

  /// 화면에서 기구를 직접 고름: 그 날 기구를 바꾸고, 이 운동은 앞으로도 그 기구로(아직 시작 안 한 다른 날도 바로).
  /// 같이 바뀐 다른 날 수를 돌려준다.
  Future<int> pickGear(DayPlan plan, PlannedExercise pe, EquipmentType type, String machine) async {
    final id = pe.exerciseId;
    await setGear(plan, pe, type, machine);
    final u = currentUser;
    if (u == null) return 0;
    u.machinePref[id] = machine;
    var n = 0;
    for (final p in myPlans) {
      if (identical(p, plan) || p.date.isBefore(today) || p.isFinished || p.isStarted || p.isRest) continue;
      for (final e in List.of(p.exercises)) {
        if (e.exerciseId != id || e.warmup || e.anyCompleted || e.machine == machine) continue;
        final opt = gearChoices(p, e).where((g) => g.$2 == machine).firstOrNull;
        if (opt == null) continue;
        await setGear(p, e, opt.$1, opt.$2);
        n++;
      }
    }
    await _save();
    return n;
  }

  /// 그 날 루틴 무게만 다시 맞추기. 바뀐 운동 수.
  Future<int> rebalanceWeights(DayPlan plan) async {
    final n = _rebalance(plan);
    if (n == 0) return 0;
    await _save();
    await resyncPartnerDay(plan);
    return n;
  }

  /// 각성 기간 남은(오늘 이후, 시작 안 한) 루틴 무게를 모두 다시 맞춘다. 바뀐 날 수.
  Future<int> rebalanceAwakenWeights() async {
    var days = 0;
    for (final p in myPlans.where((p) => awakeningOn(p.date) && !p.date.isBefore(today) && !p.isRest && !p.skipped && !p.isFinished && !p.isStarted).toList()) {
      if (_rebalance(p) > 0) days++;
    }
    if (days > 0) await _save();
    return days;
  }

  /// 자세에 따라 타깃이 바뀌는 운동의 부위를 바꾼다(덤벨 풀오버: 등 → 가슴).
  Future<void> setExerciseTarget(DayPlan plan, PlannedExercise pe, MuscleGroup? group) async {
    _markCustom(plan);
    pe.groupOverride = group;
    await _save();
    await resyncPartnerDay(plan);
  }

  /// 오늘 컨디션 적용: 같은 부위 구성으로 무게 배율·시간 예산만 바꿔 다시 뽑는다.
  /// [condition] 1~10, [loadFactor] 0.5~1.1, [minutes] 오늘 운동 시간.
  Future<DayPlan?> applyCondition(
    DateTime date, {
    required int condition,
    required double loadFactor,
    required int minutes,
  }) async {
    final u = currentUser;
    if (u == null) return null;
    var existing = planOn(date);
    if (existing == null || existing.isRest) {
      existing = await regenerateDay(date);
      if (existing == null) return null;
    }
    if (existing.isFinished) return existing;

    List<PlannedExercise> exercises;
    var trimmed = false;
    final keepAll = awakeningOn(existing.date); // 각성모드: 운동·세트는 그대로, 무게만
    if (existing.partnerName != null || keepAll) {
      // 파트너 운동일: 운동 구성은 그대로 두고(파트너와 같은 운동), 내 무게만 배율 적용.
      exercises = [
        for (final pe in existing.exercises)
          pe.copyWith(sets: [
            for (final s in pe.sets)
              SetEntry(
                targetReps: s.targetReps,
                level: s.level,
                speed: s.speed,
                extra: s.extra,
                targetWeight: s.targetWeight > 0
                    ? max(
                        exerciseById(pe.exerciseId)!.loadType.increment,
                        LoadEstimator.roundTo(
                          exerciseById(pe.exerciseId)!.scaleLoad(s.targetWeight, loadFactor / existing.loadFactor),
                          exerciseById(pe.exerciseId)!.loadType.increment,
                        ),
                      )
                    : 0,
              ),
          ]),
      ];
      // 시간을 줄였으면 뒤쪽(보조) 운동부터 뺀다. 유산소는 마지막에 남긴다.
      while (!keepAll && exercises.length > 1 && SessionGenerator.estimateMinutes(exercises) > minutes) {
        final idx = exercises.lastIndexWhere((e) => exerciseById(e.exerciseId)!.loadType != LoadType.cardio);
        exercises.removeAt(idx < 0 ? exercises.length - 1 : idx);
        trimmed = true;
      }
    } else if (existing.custom) {
      // 직접 손본 루틴: 운동은 그대로, 무게는 배율만 바꾸고 시간은 세트 수로 맞춘다.
      final from = existing.loadFactor;
      exercises = [
        for (final pe in existing.exercises)
          if (pe.warmup || pe.anyCompleted)
            pe
          else
            _rescale(pe, from, loadFactor, steps: stepForPlan(existing)),
      ];
      exercises = SessionGenerator.fitSets(exercises, minutes, maxSets: u.mainSets ?? 4);
      // 세트를 기본 수까지 늘려도 시간이 남으면 그 날 부위 운동을 더 넣는다(내가 고른 운동은 그대로).
      if (SessionGenerator.estimateMinutes(exercises) < minutes - 8) {
        final fresh = SessionGenerator(SessionRequest(
          groups: existing.focus,
          available: availableFor(existing),
          progress: progress,
          profile: u,
          minutesBudget: minutes + 30,
          intensityFactor: existing.intensityFactor,
          loadFactor: loadFactor,
          now: dateOnly(date),
          equipmentMax: maxForPlan(existing),
          equipmentStep: stepForPlan(existing),
          machines: machinesForPlan(existing),
          machineLastUsed: machineLastUsed,
          seed: dateOnly(date).millisecondsSinceEpoch ~/ 86400000,
        )).generate();
        final have = {for (final e in exercises) e.exerciseId};
        final strength = exercises.where((e) => !e.warmup && exerciseById(e.exerciseId)?.loadType != LoadType.cardio).length;
        var added = 0;
        for (final e in fresh) {
          if (e.warmup || have.contains(e.exerciseId) || exerciseById(e.exerciseId)?.loadType == LoadType.cardio) continue;
          if (strength + added >= 9) break;
          final at = exercises.lastIndexWhere((x) => !x.warmup && exerciseById(x.exerciseId)?.loadType != LoadType.cardio) + 1;
          final trial = List.of(exercises)..insert(at, e);
          if (SessionGenerator.estimateMinutes(trial) > minutes) continue;
          exercises = trial;
          have.add(e.exerciseId);
          added++;
        }
      }
    } else {
      exercises = SessionGenerator(SessionRequest(
        groups: existing.focus,
        available: availableFor(existing),
        progress: progress,
        profile: u,
        minutesBudget: minutes,
        intensityFactor: existing.intensityFactor,
        loadFactor: loadFactor,
        now: dateOnly(date),
        equipmentMax: maxForPlan(existing),
        equipmentStep: stepForPlan(existing),
        machines: machinesForPlan(existing),
        machineLastUsed: machineLastUsed,
        seed: dateOnly(date).millisecondsSinceEpoch ~/ 86400000,
        cardioOverride: existing.custom ? existing.focus.contains(MuscleGroup.cardio) : null,
      )).generate();
      // 운동 개수 상한 때문에 시간이 남으면 세트를 늘려 채운다.
      exercises = SessionGenerator.fitSets(exercises, minutes, shrink: false, maxSets: u.mainSets ?? 4);
    }
    final plan = DayPlan(
      id: existing.id,
      userId: u.id,
      date: existing.date,
      kind: DayKind.workout,
      focus: existing.focus,
      exercises: exercises,
      estimatedMinutes: SessionGenerator.estimateMinutes(exercises),
      intensityFactor: existing.intensityFactor,
      loadFactor: loadFactor,
      condition: condition,
      custom: existing.custom && existing.partnerName == null && !keepAll,
      budgetMinutes: minutes,
      title: existing.title,
      partnerName: existing.partnerName,
      partnerWeights: existing.partnerWeights,
      members: List.of(existing.members),
      memberWeights: existing.memberWeights,
    );
    _copyVenue(existing, plan);
    _data.plans.remove(existing);
    _data.plans.add(plan);
    await _save();
    if (plan.partnerName != null) {
      if (groupIntensitySync(plan, [condition, for (final c in partnerConditionsOn(plan.date)) c.condition])) await _save();
      // 파트너도 내 컨디션을 보고, 줄인 시간은 둘이 같은 루틴이어야 하므로 다시 보낸다.
      if (trimmed) {
        unawaited(_publishPublic().catchError((_) {}));
        await resyncPartnerDay(plan);
      } else {
        unawaited(_publishPublic().then((_) => _pingCondition(plan)).catchError((_) {}));
      }
    }
    return plan;
  }

  /// 장비(벨트·스트랩 등)로 올린 %를 뺀 복사본(처방·수행 무게 모두). 진행 계산용.
  PlannedExercise _ungear(PlannedExercise pe, Exercise ex, Map<EquipmentType, double> steps) {
    final step = steps[pe.equipmentType] ?? ex.loadType.increment;
    double down(double w) => w <= 0 ? w : gearScale(w, 100 + pe.gearPct, 100, step);
    return pe.copyWith(sets: [
      for (final s in pe.sets)
        SetEntry(
          targetReps: s.targetReps,
          targetWeight: down(s.targetWeight),
          doneReps: s.doneReps,
          doneWeight: s.doneWeight == null ? null : down(s.doneWeight!),
          completed: s.completed,
          level: s.level,
          doneLevel: s.doneLevel,
          extra: s.extra,
          speed: s.speed,
          doneSpeed: s.doneSpeed,
        ),
    ])
      ..gearPct = 0;
  }

  /// 오늘부터 아직 안 한 운동 무게를 지금 장비 %에 맞춘다(장비·주의 부위를 바꾸거나 장비 없이 만든 운동).
  void _syncGear() {
    final u = currentUser;
    if (u == null) return;
    final cautions = u.cautions.difference(u.injuries);
    for (final p in myPlans) {
      if (p.isFinished || p.isRest || dateOnly(p.date).isBefore(dateOnly(today))) continue;
      final steps = stepForPlan(p);
      for (final pe in p.exercises) {
        if (pe.warmup || pe.anyCompleted) continue;
        final ex = exerciseById(pe.exerciseId);
        if (ex == null) continue;
        final want = pe.sets.any((s) => s.targetWeight > 0) ? gearPct(ex, u.gear, cautions) : 0;
        if (want == pe.gearPct) continue;
        final step = steps[pe.equipmentType] ?? ex.loadType.increment;
        final r = (100 + want) / (100 + pe.gearPct);
        for (var i = 0; i < pe.sets.length; i++) {
          final s = pe.sets[i];
          if (s.targetWeight <= 0) continue;
          pe.sets[i] = SetEntry(
            targetReps: s.targetReps,
            targetWeight: gearScale(s.targetWeight, 100 + pe.gearPct, 100 + want, step),
            level: s.level,
            speed: s.speed,
            extra: s.extra,
          );
        }
        final fr = pe.fresh;
        if (fr != null) pe.fresh = [for (final w in fr) w * r];
        pe.gearPct = want;
      }
    }
  }

  /// 무게 배율만 [from] → [to]로 바꾼 복사본. 피로로 덜어 둔 무게는 덜기 전 무게 기준으로 바꾸고
  /// 피로는 저장할 때 다시 계산되게 한다. 85% 미만으로 낮춘 날은 횟수 +2(생성기와 같은 규칙).
  PlannedExercise _rescale(PlannedExercise pe, double from, double to, {Map<EquipmentType, double> steps = const {}}) {
    final ex = exerciseById(pe.exerciseId);
    if (ex == null || ex.loadType == LoadType.cardio) return pe;
    final step = steps[pe.equipmentType] ?? ex.loadType.increment;
    final ratio = from > 0 ? to / from : 1.0;
    final weighted = ex.loadType != LoadType.bodyweight;
    final repDelta = !weighted ? 0 : (to < 0.85 && from >= 0.85 ? 2 : to >= 0.85 && from < 0.85 ? -2 : 0);
    final f = pe.fresh;
    final sets = [
      for (var i = 0; i < pe.sets.length; i++)
        () {
          final s = pe.sets[i];
          final base = f != null && i < f.length ? f[i] : s.targetWeight;
          return SetEntry(
            targetReps: s.targetWeight > 0 ? max(1, s.targetReps + repDelta) : s.targetReps,
            targetWeight: s.targetWeight > 0 ? max(step, LoadEstimator.roundTo(ex.scaleLoad(base, ratio), step)) : s.targetWeight,
            level: s.level,
            speed: s.speed,
            extra: s.extra,
          );
        }(),
    ];
    return pe.copyWith(sets: sets)..fatiguePct = pe.fatiguePct < 0 ? -1 : 0;
  }

  /// 세션 완료 → 진행 상태 갱신. 운동별 한 줄 메시지를 돌려준다.
  /// [rpe] 운동 후 체감 강도 1~10.
  Future<List<String>> finishDay(DayPlan plan, {int? rpe}) async {
    final msgs = <String>[];
    // 지난 날 기록을 나중에 입력: 그 날 운동한 것으로(오늘 근육을 쓴 걸로 치지 않게).
    final pastEntry = dateOnly(plan.date).isBefore(today);
    final now = pastEntry
        ? dateOnly(plan.date).add(Duration(hours: currentUser?.workoutHour ?? 19, minutes: plan.estimatedMinutes))
        : DateTime.now();
    if (pastEntry) {
      plan.startedAt = null;
      plan.endedAt = null;
    }
    plan.rpe = rpe;
    _promoteWarmups(only: plan);
    final progressed = <String>{};
    for (final pe0 in plan.exercises) {
      if (!pe0.anyCompleted || pe0.warmup || pe0.skipMine) continue;
      final ex = exerciseById(pe0.exerciseId);
      if (ex == null) continue;
      // 장비로 올린 무게는 빼고 진행을 계산한다(안 그러면 할 때마다 장비 %만큼 기준이 오른다).
      final pe = pe0.gearPct > 0 ? _ungear(pe0, ex, stepForPlan(plan)) : pe0;
      // 처음 하는 운동의 기준 무게. 컨디션으로 낮춘 날이면 배율을 되돌려 평소 무게로 잡는다.
      final top = pe.topSet;
      // 앞 운동 피로로 덜어 둔 무게였으면 덜기 전 무게로.
      final topW = pe.fresh != null && pe.fresh!.isNotEmpty ? pe.fresh!.reduce(max) : top.targetWeight;
      final baseline = plan.loadFactor > 0 && plan.loadFactor != 1.0
          ? LoadEstimator.roundTo(topW / plan.loadFactor, ex.loadType.increment)
          : topW;
      final baseReps = plan.loadFactor < 0.85 && ex.loadType != LoadType.cardio && ex.loadType != LoadType.bodyweight
          ? top.targetReps - 2
          : top.targetReps;
      final cur = progress.putIfAbsent(
        pe.exerciseId,
        () => ExerciseProgress(
          exerciseId: pe.exerciseId,
          workingWeight: baseline,
          targetReps: baseReps,
        ),
      );
      if (cur.workingWeight == 0 && baseline > 0) {
        cur.workingWeight = baseline;
      }
      // 같은 종류 기구가 여러 대: 이 기구에서의 무게를 기준으로 판정(처음 쓰는 기구면 오늘 처방 무게).
      if (pe.machine != null) {
        final mw = cur.machineWeights[pe.equipmentType.weightKey(pe.machine)];
        if (mw != null && mw > 0) {
          cur.workingWeight = mw;
        } else if (baseline > 0 && pe.equipmentType.perMachine) {
          // 주의 부위라 60%로 낮춘 처방이면 되돌려서 기준을 잡는다(안 그러면 할 때마다 60%씩 줄어든다).
          cur.workingWeight = (pe.note ?? '').contains('주의 · 가볍게') ? LoadEstimator.roundTo(ex.scaleLoad(baseline, 1 / 0.6), ex.loadType.increment) : baseline;
        }
      }
      // 술자리·디로드로 일부러 낮춘 날도 '가벼운 날'로 쳐서 기준 무게를 깎지 않는다.
      final lf = (plan.loadFactor > 0 ? plan.loadFactor : 1.0) * (plan.alcLoad > 0 ? plan.alcLoad : 1.0);
      final r = Progression.apply(pe, cur, now, loadFactor: lf, rpe: rpe);
      cur.lastGrip = pe.grip;
      msgs.add('${ex.name}: ${r.message}');
      progressed.add(pe.exerciseId);
    }
    _refreshUpcomingWeights(plan, progressed);
    plan.finishedAt = now;
    if (plan.startedAt != null) plan.endedAt = now;
    final me = currentUser;
    if (me != null && plan.userId == me.id) {
      msgs.addAll(applyLiftPrs(me, plan, now));
      if (me.levelAuto) {
        final a = LevelAssessor.assess(me);
        if (a.hasData) me.level = a.level;
      }
    }

    // 계획 대비 실제 수행 → 다음 루틴 볼륨 보정.
    final u = currentUser;
    if (u != null && plan.exercises.isNotEmpty) {
      final planned = plan.estimatedMinutes;
      final actual = plan.actualMinutes;
      final ratio = plan.completionRatio;
      final extra = plan.extraSetsDone;
      var delta = 0.0;
      final why = <String>[];
      if (ratio >= 0.9 && extra >= 3) {
        delta += 0.05;
        why.add('추가 세트 $extra개');
      }
      if (ratio >= 0.95 && actual != null && planned > 0 && actual >= 15 && actual < planned * 0.7) {
        delta += 0.05;
        why.add('계획 $planned분보다 빨리($actual분) 끝냄');
      }
      if (ratio < 0.7) {
        delta -= 0.05;
        why.add('수행 ${(ratio * 100).round()}%');
      } else if (actual != null && planned > 0 && actual > planned * 1.4 && (rpe ?? 0) >= 8) {
        delta -= 0.05;
        why.add('계획 $planned분보다 많이 걸림($actual분)');
      }
      if (delta != 0) {
        u.volumeBias = (u.volumeBias + delta).clamp(0.8, 1.3);
        msgs.add('⏱ ${why.join(' · ')} → 다음 루틴 볼륨 ${delta > 0 ? '+' : ''}${(delta * 100).round()}% (현재 ${(u.volumeBias * 100).round()}%)');
      } else if (actual != null) {
        msgs.add('⏱ 실제 $actual분 / 계획 $planned분 · 볼륨 유지');
      }
    }
    await _save();
    return msgs;
  }

  /// 루틴 메모의 '처음 하는 운동 / 마지막 수행 N일 전'은 루틴을 만들 때 기준이라, 그 뒤에 한 운동이면
  /// 틀려진다. 보여줄 때 지금 기록으로 바꿔 쓴다(그 날짜 기준 며칠 전).
  static String liveNote(String note, ExerciseProgress? prog, DateTime planDate) {
    final m = RegExp(r'(처음 하는 운동|마지막 수행 \d+일 전)( · )?').firstMatch(note);
    if (m == null) return note;
    String label;
    if (prog == null) {
      label = '처음 하는 운동';
    } else if (prog.lastPerformed == null) {
      label = '';
    } else {
      final days = dateOnly(planDate).difference(dateOnly(prog.lastPerformed!)).inDays;
      label = days <= 0 ? '오늘 이미 함' : '마지막 수행 $days일 전';
    }
    final rep = label.isEmpty ? '' : '$label${m.group(2) ?? ''}';
    return note.replaceRange(m.start, m.end, rep);
  }

  /// 운동을 마치면 그 뒤 날짜의 (아직 손대지 않은) 혼자 루틴에 같은 운동이 있으면 방금 기록으로 무게를 다시 잡는다.
  /// 주간 루틴은 미리 만들어 두기 때문에, 안 그러면 예전 추정 무게가 그대로 남는다.
  void _refreshUpcomingWeights(DayPlan done, Set<String> ids) {
    final u = currentUser;
    if (u == null || ids.isEmpty) return;
    for (final p in myPlans) {
      if (!p.date.isAfter(done.date) || p.isFinished || p.isRest || p.custom || p.partnerName != null) continue;
      if (p.exercises.any((e) => e.anyCompleted)) continue;
      var changed = false;
      for (var i = 0; i < p.exercises.length; i++) {
        final pe = p.exercises[i];
        if (pe.warmup || pe.personal || !ids.contains(pe.exerciseId)) continue;
        final ex = exerciseById(pe.exerciseId);
        if (ex == null) continue;
        final next = _planSingle(ex, u, p);
        if (next.equipmentType != pe.equipmentType) continue;
        p.exercises[i] = next;
        changed = true;
      }
      if (changed) p.estimatedMinutes = SessionGenerator.estimateMinutes(p.exercises);
    }
  }

  Future<void> reopenDay(DayPlan plan) async {
    plan.finishedAt = null;
    await _save();
  }

  // ───────── 파트너 (계정 연동) ─────────

  List<PartnerLink> get partners => _data.partners;
  List<InboxItem> inbox = const [];

  // ───────── 친구 채팅 안 읽음 ─────────

  final _chatSubs = <String, StreamSubscription<List<ChatMessage>>>{};
  final _chatLatest = <String, List<ChatMessage>>{};

  String? get _myUid => cloudSignedIn ? CloudSync.instance.user?.uid : null;

  /// 친구별 최근 메시지 구독을 파트너 목록에 맞춘다(추가된 친구는 구독, 삭제된 친구는 해제).
  StreamSubscription<int>? _inboxSub;
  Timer? _inboxDebounce;

  /// 받은편지함을 실시간으로 본다: 파트너가 운동 바꾸기를 제안하면 바로 수락/거절 창이 뜬다.
  void _watchInbox() {
    if (_inboxSub != null || !cloudSignedIn) return;
    try {
      _inboxSub = CloudSync.instance.inboxStream().listen((_) {
        _inboxDebounce?.cancel();
        _inboxDebounce = Timer(const Duration(milliseconds: 800), () => refreshInbox());
      }, onError: (_) {});
    } catch (_) {}
  }

  void watchChats() {
    _watchInbox();
    final me = _myUid;
    final want = <String, PartnerLink>{
      if (me != null)
        for (final p in _data.partners)
          if (!p.pending) chatPairId(me, p.uid): p,
    };
    for (final k in _chatSubs.keys.toList()) {
      if (!want.containsKey(k)) {
        _chatSubs.remove(k)?.cancel();
        _chatLatest.remove(k);
      }
    }
    for (final k in want.keys) {
      if (_chatSubs.containsKey(k)) continue;
      try {
        _chatSubs[k] = CloudSync.instance.chatLatestStream(k).listen((msgs) {
          _chatLatest[k] = msgs;
          notifyListeners();
        }, onError: (_) {});
      } catch (_) {}
    }
  }

  List<ChatMessage> _chatOf(PartnerLink p) {
    final me = _myUid;
    if (me == null) return const [];
    return _chatLatest[chatPairId(me, p.uid)] ?? const [];
  }

  /// 마지막 메시지(미리보기용). 없으면 null.
  ChatMessage? lastChat(PartnerLink p) => _chatOf(p).firstOrNull;

  /// 안 읽은 메시지 수. 읽은 적이 없으면(앱 업데이트 직후) 최근 하루치만 센다.
  int unreadFor(PartnerLink p) {
    final me = _myUid;
    if (me == null) return 0;
    final since = p.readAt ?? DateTime.now().subtract(const Duration(hours: 24));
    return _chatOf(p).where((m) => m.fromUid != me && m.at.isAfter(since)).length;
  }

  int get unreadTotal => _data.partners.fold(0, (n, p) => n + unreadFor(p));

  /// 채팅 화면을 열거나 새 메시지를 본 시점으로 읽음 표시.
  Future<void> markChatRead(PartnerLink p) async {
    final now = DateTime.now();
    if (unreadFor(p) == 0 && p.readAt != null && now.difference(p.readAt!).inMinutes < 1) return;
    p.readAt = now;
    notifyListeners();
    await _save();
  }

  Future<void> _publishPublic() async {
    final u = currentUser;
    if (u == null || !cloudSignedIn) return;
    await CloudSync.instance.publishPublic(PartnerProfile.build(
      uid: CloudSync.instance.user!.uid,
      me: u,
      available: availableEquipment,
      progress: progress,
      plans: myPlans,
      handle: myHandle,
      gyms: gyms,
    ));
  }

  Future<void> refreshInbox() async {
    watchChats();
    if (!cloudSignedIn) return;
    unawaited(checkLinkedGyms().catchError((_) {}));
    unawaited(syncEquipmentPhotos().catchError((_) {}));
    unawaited(loadOfficialGyms().catchError((_) {}));
    try {
      final all = await CloudSync.instance.readInbox();
      // 운동 바꾸기 제안·답장·컨디션 알림은 따로 처리한다(루틴 동기화와 섞지 않음).
      final raw = <InboxItem>[];
      final proposals = <InboxItem>[];
      for (final it in all) {
        if (it.op == null) {
          raw.add(it);
        } else if (it.op == 'swap' && it.date != null) {
          final p = planOn(it.date!);
          if (p != null && !p.isFinished && _isMember(p, it.fromUid, it.fromName)) {
            proposals.add(it);
          } else {
            unawaited(CloudSync.instance.deleteInbox(it.id).catchError((_) {}));
          }
        } else if (it.op == 'swapYes' || it.op == 'swapNo') {
          final a = exerciseById(it.fromEx ?? '')?.name ?? '운동';
          final b = exerciseById(it.toEx ?? '')?.name ?? '새 운동';
          lastPartnerNotice = it.op == 'swapYes'
              ? '${it.fromName} 님이 $a → $b 바꾸기를 수락했어요.'
              : '${it.fromName} 님은 $a 그대로 할게요(바꾸기 거절).';
          unawaited(CloudSync.instance.deleteInbox(it.id).catchError((_) {}));
        } else {
          // 'cond' 등: 알림만(컨디션은 아래에서 새로 읽는다).
          unawaited(CloudSync.instance.deleteInbox(it.id).catchError((_) {}));
        }
      }
      swapProposals = proposals;
      // 같은 파트너가 같은 날짜로 여러 번 보낸 루틴(수정할 때마다 전송)은 가장 최근 것 하나만 남긴다.
      final newestJoint = <String, InboxItem>{};
      DateTime atOf(InboxItem i) => (i.code == null ? null : decodeRoutine(i.code!)?.at) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final items = <InboxItem>[];
      for (final it in raw) {
        if (it.type != InboxType.joint || it.date == null) {
          items.add(it);
          continue;
        }
        final k = '${it.fromUid}|${dateKey(it.date!)}';
        final prev = newestJoint[k];
        if (prev == null || atOf(it).isAfter(atOf(prev))) {
          if (prev != null) unawaited(CloudSync.instance.deleteInbox(prev.id).catchError((_) {}));
          newestJoint[k] = it;
        } else {
          unawaited(CloudSync.instance.deleteInbox(it.id).catchError((_) {}));
        }
      }
      items.addAll(newestJoint.values);
      // 수락/거절 답장은 자동 처리하고 지운다. 요청·루틴은 화면에 남겨 사용자가 결정.
      final keep = <InboxItem>[];
      var changed = false;
      for (final it in items) {
        if (it.type == InboxType.partnerAccept) {
          final i = _data.partners.indexWhere((p) => p.uid == it.fromUid);
          if (i >= 0) {
            _data.partners[i].pending = false;
            _data.partners[i].name = it.fromName;
          } else {
            _data.partners.add(PartnerLink(uid: it.fromUid, name: it.fromName, handle: it.fromHandle));
          }
          changed = true;
          lastPartnerNotice = '${it.fromName} 님이 파트너 요청을 수락했어요.';
          try {
            await CloudSync.instance.deleteInbox(it.id);
          } catch (_) {}
        } else if (it.type == InboxType.partnerDecline) {
          _data.partners.removeWhere((p) => p.uid == it.fromUid);
          changed = true;
          lastPartnerNotice = '${it.fromName} 님이 파트너 요청을 거절했어요.';
          try {
            await CloudSync.instance.deleteInbox(it.id);
          } catch (_) {}
        } else if (it.type == InboxType.jointAccepted) {
          final d = it.date;
          lastPartnerNotice = d == null
              ? '${it.fromName} 님이 파트너 루틴을 수락했어요.'
              : '${it.fromName} 님이 ${d.month}/${d.day} 파트너 루틴을 수락했어요. 둘 다 같은 루틴으로 뜹니다.';
          try {
            await CloudSync.instance.deleteInbox(it.id);
          } catch (_) {}
          notifyListeners();
        } else if (it.type == InboxType.joint && it.date != null && it.code != null) {
          // 이미 그 파트너와 잡아둔 날이면 받은편지함에 쌓지 않고 바로 맞춘다.
          // 두 사람이 엇갈려 보냈으면(서로 공유) 더 최근에 바뀐 루틴 하나만 남긴다.
          final existing = planOn(it.date!);
          final started = existing != null && (existing.isFinished || existing.exercises.any((e) => e.anyCompleted));
          if (existing != null && _isMember(existing, it.fromUid, it.fromName)) {
            final incomingAt = decodeRoutine(it.code!)?.at;
            final newer = existing.jointAt == null || incomingAt == null || incomingAt.isAfter(existing.jointAt!);
            if (started) {
              // 이미 운동을 시작한 날은 바꾸지 않는다.
              try {
                await CloudSync.instance.deleteInbox(it.id);
              } catch (_) {}
            } else if (newer) {
              await _applyJointSilently(it);
              lastPartnerNotice = '${it.fromName} 님이 ${it.date!.month}/${it.date!.day} 루틴을 바꿔서 내 것도 맞췄어요.';
              changed = true;
            } else {
              // 내 쪽이 더 최근: 상대 앱이 내 루틴을 받아 맞춘다. 옛 것은 버린다.
              try {
                await CloudSync.instance.deleteInbox(it.id);
              } catch (_) {}
            }
          } else {
            keep.add(it);
          }
        } else {
          keep.add(it);
        }
      }
      inbox = keep;
      try {
        await _refreshPartnerConditions();
      } catch (_) {}
      if (changed) {
        await _save();
      } else {
        notifyListeners();
      }
    } catch (_) {}
  }

  /// 마지막 파트너 관련 알림(수락/거절). 화면에서 한 번 보여주고 지운다.
  String? lastPartnerNotice;

  /// 파트너 운동일(dateKey) → 함께하는 사람들이 입력한 컨디션. 받은편지함 갱신 때 같이 가져온다.
  Map<String, List<PartnerCondition>> partnerConditions = {};

  PartnerCondition? partnerConditionOn(DateTime d) => partnerConditions[dateKey(d)]?.firstOrNull;
  List<PartnerCondition> partnerConditionsOn(DateTime d) => partnerConditions[dateKey(d)] ?? const [];
  PartnerCondition? conditionOf(DateTime d, String name) =>
      partnerConditionsOn(d).where((c) => c.name == name).firstOrNull;

  Future<void> _refreshPartnerConditions() async {
    final today = this.today;
    final days = myPlans.where((p) =>
        p.partnerName != null && !p.isFinished && !p.date.isBefore(today) && p.date.difference(today).inDays <= 7);
    final cache = <String, PartnerProfile?>{};
    final next = <String, List<PartnerCondition>>{};
    for (final p in days) {
      for (final m in membersOf(p)) {
        final pp = cache[m.uid] ??= await CloudSync.instance.fetchPartner(m.uid);
        final key = dateKey(p.date);
        final c = pp?.dayCondition[key];
        if (c != null) (next[key] ??= []).add(PartnerCondition(name: pp!.name, condition: c, load: pp.dayLoad[key] ?? 1.0));
      }
    }
    partnerConditions = next;
    // 함께 하는 사람이 컨디션을 넣었으면 세트 수를 모두 중 가장 안 좋은 컨디션에 맞춘다.
    var changed = false;
    for (final p in days) {
      if (groupIntensitySync(p, [?p.condition, for (final c in next[dateKey(p.date)] ?? const <PartnerCondition>[]) c.condition])) changed = true;
    }
    if (changed) await _save();
  }

  /// 화면 어디서든 짧은 안내를 띄울 때.
  static final messenger = GlobalKey<ScaffoldMessengerState>();
  String? lastNotice;
  void _notice(String m) {
    lastNotice = m;
    try {
      messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(m)));
    } catch (_) {} // 화면이 없을 때(테스트 등)
  }

  /// 각성모드 기간인 날인지.
  bool awakeningOn(DateTime d) {
    final u = currentUser;
    if (u == null || u.awakenFrom == null || u.awakenTo == null) return false;
    final x = dateOnly(d);
    return !x.isBefore(dateOnly(u.awakenFrom!)) && !x.isAfter(dateOnly(u.awakenTo!));
  }

  bool get awakening => awakeningOn(today);

  /// 각성모드는 한번 켜면 기간이 끝날 때까지 못 끈다: 다른 기기·백업으로 데이터가 바뀌어도 기간을 살린다.
  (String, DateTime, DateTime)? _awakenSnapshot() {
    final u = currentUser;
    if (u == null || !awakening) return null;
    return (u.name, u.awakenFrom!, u.awakenTo!);
  }

  void _restoreAwaken((String, DateTime, DateTime)? snap) {
    if (snap == null) return;
    final u = currentUser;
    if (u == null) return;
    if (u.awakenTo == null || u.awakenTo!.isBefore(snap.$3)) {
      u.awakenFrom = snap.$2;
      u.awakenTo = snap.$3;
    }
  }

  /// 각성모드라 이 날 루틴을 줄이거나 바꿀 수 없으면 안내하고 true.
  bool _awakenBlocks(DateTime d, [String what = '루틴을 빼거나 바꿀']) {
    if (!awakeningOn(d)) return false;
    final p = planOn(d);
    if (p != null && p.isFinished) return false;
    _notice('🔥 각성모드: 기간 동안 $what 수 없어요.');
    return true;
  }

  /// 각성모드 시작: 오늘부터 [days]일. 그 기간 루틴을 미리 짜 두고, 파트너 날은 혼자 하는 날로.
  Future<void> startAwakening(int days) async {
    final u = currentUser;
    if (u == null || awakening) return;
    final from = today;
    final to = today.add(Duration(days: days - 1));
    for (final p in myPlans.where((p) => p.partnerName != null && !p.isFinished && !p.date.isBefore(from) && !p.date.isAfter(to)).toList()) {
      await clearPartnerDay(p.date);
    }
    await generatePlans(from: from, to: to, restDays: manualRestDays);
    u.awakenFrom = from;
    u.awakenTo = to;
    await _save();
  }

  /// 각성모드 기간 늘리기(줄이기는 안 됨). 늘어난 날짜 루틴을 짜 둔다.
  Future<void> extendAwakening(int days) async {
    final u = currentUser;
    if (u == null || !awakening || days <= 0) return;
    final from = dateOnly(u.awakenTo!).add(const Duration(days: 1));
    final to = dateOnly(u.awakenTo!).add(Duration(days: days));
    for (final p in myPlans.where((p) => p.partnerName != null && !p.isFinished && !p.date.isBefore(from) && !p.date.isAfter(to)).toList()) {
      await clearPartnerDay(p.date);
    }
    await generatePlans(from: from, to: to, restDays: manualRestDays);
    u.awakenTo = to;
    await _save();
  }

  /// 각성모드 기간에 남은 운동일 수(오늘 포함, 안 끝낸 것).
  int get awakenLeft {
    final u = currentUser;
    if (!awakening || u == null) return 0;
    return myPlans.where((p) => awakeningOn(p.date) && !p.date.isBefore(today) && !p.isRest && !p.skipped && !p.isFinished).length;
  }

  /// [p] 루틴을 각성 기간의 다음 빈 날(휴식일·계획 없는 날, 오늘 이후)로 옮기고 [p]는 휴식 표시. 옮긴 날짜, 없으면 null.
  DateTime? _awakenMove(DayPlan p) {
    final u = currentUser;
    if (u == null || u.awakenTo == null) return null;
    final end = dateOnly(u.awakenTo!);
    var d = dateOnly(p.date).isBefore(today) ? today : dateOnly(p.date).add(const Duration(days: 1));
    while (!d.isAfter(end)) {
      final there = planOn(d);
      if (there == null || (there.isRest && !there.isFinished && !there.skipped)) {
        final moved = DayPlan.fromJson({...p.toJson(), 'id': newId(), 'date': dateKey(d)})
          ..skipped = false
          ..gymConfirmed = false;
        if (there != null) _data.plans.remove(there);
        _data.plans.add(moved);
        p.skipped = true;
        return d;
      }
      d = d.add(const Duration(days: 1));
    }
    return null;
  }

  /// 각성 기간에 못 한 지난 운동일은 남은 휴식일로 밀어 넣는다.
  void _awakenCatchUp() {
    final u = currentUser;
    if (u == null || u.awakenFrom == null || !awakening) return;
    final missed = myPlans
        .where((p) => awakeningOn(p.date) && p.date.isBefore(today) && !p.isRest && !p.skipped && !p.isFinished && !p.exercises.any((e) => e.anyCompleted))
        .toList()
      ..sort((x, y) => x.date.compareTo(y.date));
    for (final p in missed) {
      if (_awakenMove(p) == null) break;
    }
  }

  /// 그 날 운동 시각: 시작했으면 시작 시각, 아니면 보통 운동 시각.
  DateTime workoutTimeOf(DayPlan p) =>
      p.startedAt ?? DateTime(p.date.year, p.date.month, p.date.day, currentUser?.workoutHour ?? 19);

  /// 술자리 전후라 조절이 필요한 날이면 조언.
  AlcoholAdvice? alcoholFor(DayPlan p) {
    final u = currentUser;
    if (u == null || u.drinks.isEmpty || p.isRest) return null;
    final a = alcoholAdvice(workoutTimeOf(p), u.drinks);
    // 각성모드: 세트는 그대로(다 해야 하니까), 무게만 조절.
    if (a != null && awakeningOn(p.date)) {
      return AlcoholAdvice(label: a.label, tip: '${a.tip} (각성모드라 세트는 그대로)', volume: 1.0, load: a.load, restAdvised: a.restAdvised);
    }
    return a;
  }

  /// 그 날짜에 잡힌 술자리(시작 시각).
  List<DateTime> drinksOn(DateTime date) =>
      [for (final d in currentUser?.drinks ?? const <DateTime>[]) if (dateOnly(d) == dateOnly(date)) d]..sort();

  Future<void> addDrink(DateTime at) async {
    final u = currentUser;
    if (u == null) return;
    final cut = today.subtract(const Duration(days: 3));
    u.drinks
      ..removeWhere((d) => d.isBefore(cut) || d == at)
      ..add(at)
      ..sort();
    await _save();
  }

  Future<void> removeDrink(DateTime at) async {
    currentUser?.drinks.remove(at);
    await _save();
  }

  Future<void> setWorkoutHour(int h) async {
    final u = currentUser;
    if (u == null) return;
    u.workoutHour = h.clamp(0, 23);
    await _save();
  }

  // ── 내 고정 세트 ──

  /// 고정 세트 운동이 맡는 부위(유산소 운동은 유산소).
  static Set<MuscleGroup> fixedSetGroups(FixedSet f) => {
        for (final id in f.exerciseIds)
          if (exerciseById(id) case final ex?) ex.loadType == LoadType.cardio ? MuscleGroup.cardio : ex.group,
      };

  /// 오늘~2주 뒤 아직 시작 안 한 운동일에 고정 세트를 넣는다(이미 같은 내용으로 넣었으면 그대로 둬서, 그 날 직접 뺀 건 다시 안 넣음).
  /// 세트를 끄거나 지우면 넣어 둔 운동을 뺀다.
  void _applyFixedSets() {
    final u = currentUser;
    if (u == null) return;
    final to = today.add(const Duration(days: 14));
    final byId = {for (final f in u.fixedSets) f.id: f};
    bool wants(FixedSet f, DayPlan p) =>
        f.exerciseIds.isNotEmpty && (f.activeOn(p.date) || (u.daySets[dateKey(p.date)]?.contains(f.id) ?? false));
    for (final p in _data.plans) {
      if (p.userId != u.id || p.date.isBefore(today) || p.date.isAfter(to)) continue;
      if (p.isFinished || p.isStarted || p.exercises.any((e) => e.anyCompleted)) continue;
      final keepAll = awakeningOn(p.date); // 각성모드: 빼지 않고 더하기만
      var restored = false;
      // 꺼지거나 지운 세트: 넣어 둔 운동 빼기
      for (final id in p.setsApplied.keys.toList()) {
        final f = byId[id];
        if (f != null && wants(f, p) && !p.isRest && !p.skipped) continue;
        if (!keepAll) {
          p.exercises.removeWhere((e) => e.fromSet == id);
          // 대신 뺐던 자동 운동은 되돌린다.
          final have = {for (final e in p.exercises) e.exerciseId};
          for (final j in p.setsRemoved[id] ?? const <Map<String, dynamic>>[]) {
            final back = PlannedExercise.fromJson(j);
            if (!have.contains(back.exerciseId)) p.exercises.add(back);
          }
          restored = true;
        }
        p.setsApplied.remove(id);
        p.setsRemoved.remove(id);
      }
      if (p.isRest || p.skipped) continue;
      var changed = false;
      for (final f in u.fixedSets) {
        if (!wants(f, p) || p.setsApplied[f.id] == f.signature) continue;
        final partner = p.partnerName != null;
        if (!keepAll) p.exercises.removeWhere((e) => e.fromSet == f.id);
        // 같은 부위 자동 운동은 내 세트로 대신(직접 넣거나 고정한 건 남김). 파트너 날은 같이 하는 루틴이라 안 건드림.
        if (f.replaceGroup && !partner && !keepAll) {
          final gs = fixedSetGroups(f);
          final removed = p.setsRemoved.putIfAbsent(f.id, () => []);
          p.exercises.removeWhere((e) {
            if (e.warmup || e.pinned || e.fromSet != null || e.anyCompleted || (e.note ?? '').startsWith('직접 추가')) return false;
            final ex = exerciseById(e.exerciseId);
            if (ex == null) return false;
            final g = ex.loadType == LoadType.cardio ? MuscleGroup.cardio : e.effectiveGroup;
            if (!gs.contains(g)) return false;
            removed.add(e.toJson());
            return true;
          });
          if (removed.isEmpty) p.setsRemoved.remove(f.id);
        }
        final have = {for (final e in p.exercises) if (!e.warmup) e.exerciseId};
        for (final id in f.exerciseIds) {
          final ex = exerciseById(id);
          if (ex == null || have.contains(id)) continue;
          final base = _planSingle(ex, u, p);
          p.exercises.add(PlannedExercise(
            exerciseId: base.exerciseId,
            equipmentType: base.equipmentType,
            restSeconds: base.restSeconds,
            sets: base.sets,
            note: '내 고정 세트 · ${f.name}',
            personal: partner,
            machine: base.machine,
            oneSide: base.oneSide,
          )
            ..fromSet = f.id
            ..grip = base.grip
            ..gearPct = base.gearPct);
        }
        p.setsApplied[f.id] = f.signature;
        changed = true;
      }
      if (changed || restored) {
        if (!p.ordered) {
          final sorted = SessionGenerator.sortSections(p.exercises, u.sectionOrder);
          p.exercises
            ..clear()
            ..addAll(sorted);
        }
        p.estimatedMinutes = SessionGenerator.estimateMinutes(p.exercises);
      }
    }
  }

  Future<void> saveFixedSet(FixedSet f) async {
    final u = currentUser;
    if (u == null) return;
    final i = u.fixedSets.indexWhere((x) => x.id == f.id);
    if (i < 0) {
      u.fixedSets.add(f);
    } else {
      u.fixedSets[i] = f;
    }
    // 내용이 바뀌었을 수 있으니 앞으로의 루틴에 다시 넣게 한다.
    for (final p in myPlans) {
      if (p.setsApplied.containsKey(f.id)) p.setsApplied[f.id] = '';
    }
    await _save();
  }

  Future<void> deleteFixedSet(String id) async {
    final u = currentUser;
    if (u == null) return;
    u.fixedSets.removeWhere((x) => x.id == id);
    for (final l in u.daySets.values) {
      l.remove(id);
    }
    await _save();
  }

  /// 그 날 이 세트를 불러왔는지(자동 포함).
  bool fixedSetOnDay(FixedSet f, DateTime date) =>
      f.activeOn(date) || (currentUser?.daySets[dateKey(date)]?.contains(f.id) ?? false);

  /// 그 날만 고정 세트 불러오기/빼기.
  Future<void> toggleFixedSetOnDay(FixedSet f, DateTime date) async {
    final u = currentUser;
    if (u == null) return;
    final key = dateKey(date);
    final list = u.daySets.putIfAbsent(key, () => []);
    if (list.contains(f.id)) {
      list.remove(f.id);
    } else {
      list.add(f.id);
    }
    if (list.isEmpty) u.daySets.remove(key);
    // 지난 날짜 기록은 정리
    final cut = dateKey(today.subtract(const Duration(days: 30)));
    u.daySets.removeWhere((k, _) => k.compareTo(cut) < 0);
    await _save();
  }

  /// 오늘~일주일 뒤, 아직 시작 안 한 루틴을 술자리에 맞춰 세트·무게를 줄이거나 되돌린다.
  void _syncAllAlcohol() {
    final u = currentUser;
    if (u == null) return;
    final from = today.subtract(const Duration(days: 1));
    final to = today.add(const Duration(days: 8));
    for (final p in _data.plans) {
      if (p.userId != u.id || p.date.isBefore(from) || p.date.isAfter(to)) continue;
      syncAlcohol(p, adjustFor(p));
    }
  }

  /// 술자리·디로드를 합친 그 날 세트·무게 배율(더 많이 줄이는 쪽).
  AlcoholAdvice? adjustFor(DayPlan p) {
    final a = alcoholFor(p);
    if (!deloadOn(p.date) || p.isRest) return a;
    final v = awakeningOn(p.date) ? 1.0 : deloadVolume;
    return AlcoholAdvice(
      label: a?.label ?? '디로드',
      tip: a?.tip ?? '',
      volume: min(a?.volume ?? 1.0, v),
      load: min(a?.load ?? 1.0, deloadLoad),
      restAdvised: a?.restAdvised ?? false,
    );
  }

  // ── 정체기 · 디로드 ──

  bool deloadOn(DateTime d) {
    final u = currentUser;
    if (u == null || u.deloadFrom == null || u.deloadTo == null) return false;
    final x = dateOnly(d);
    return !x.isBefore(dateOnly(u.deloadFrom!)) && !x.isAfter(dateOnly(u.deloadTo!));
  }

  bool get deloading => deloadOn(today);

  List<Plateau> get plateaus =>
      findPlateaus(myPlans, today, resetAt: currentUser?.plateauReset ?? const {}, view: weightView);

  /// 지금 디로드를 권하면 그 이유들(디로드 중·각성모드·'나중에' 일주일 안이면 null).
  DeloadAdvice? get deloadSuggestion {
    final u = currentUser;
    if (u == null || deloading || awakening) return null;
    if (u.deloadSnooze != null && today.difference(dateOnly(u.deloadSnooze!)).inDays < 7) return null;
    final end = u.deloadTo != null && dateOnly(u.deloadTo!).isBefore(today) ? dateOnly(u.deloadTo!) : null;
    final a = deloadAdvice(myPlans, today, lastDeloadEnd: end, plateaus: plateaus);
    return a.recommended ? a : null;
  }

  /// 오늘부터 일주일 디로드: 그 기간 시작 안 한 루틴의 세트·무게를 줄인다(끝나면 저절로 되돌아감).
  Future<void> startDeload() async {
    final u = currentUser;
    if (u == null || deloading) return;
    if (awakening) {
      _notice('🔥 각성모드 중엔 디로드를 할 수 없어요. 기간이 끝나고!');
      return;
    }
    u.deloadFrom = today;
    u.deloadTo = today.add(const Duration(days: deloadDays - 1));
    await _save();
  }

  /// 디로드 일찍 끝내기: 내일부터 평소대로.
  Future<void> endDeload() async {
    final u = currentUser;
    if (u == null || !deloading) return;
    final p = planOn(today);
    final keepToday = p != null && (p.isStarted || p.isFinished || p.exercises.any((e) => e.anyCompleted));
    u.deloadTo = keepToday ? today : today.subtract(const Duration(days: 1));
    if (dateOnly(u.deloadTo!).isBefore(dateOnly(u.deloadFrom!))) {
      u.deloadFrom = null;
      u.deloadTo = null;
    }
    await _save();
  }

  Future<void> snoozeDeload() async {
    final u = currentUser;
    if (u == null) return;
    u.deloadSnooze = today;
    await _save();
  }

  /// 정체기 운동: 기준 무게를 10% 낮춰 다시 쌓는다. 앞으로 짤 루틴부터 반영.
  Future<void> resetPlateau(String exerciseId) async {
    final u = currentUser;
    final ex = exerciseById(exerciseId);
    if (u == null || ex == null) return;
    final pr = progress[exerciseId];
    if (pr != null) {
      final step = ex.loadType.increment;
      double down(double w) => w <= 0 ? w : max(step, LoadEstimator.roundTo(ex.scaleLoad(w, 0.9), step));
      pr.workingWeight = down(pr.workingWeight);
      for (final k in pr.machineWeights.keys.toList()) {
        pr.machineWeights[k] = down(pr.machineWeights[k]!);
      }
      pr.consecutiveFail = 0;
      pr.consecutiveSuccess = 0;
    }
    u.plateauReset[exerciseId] = today;
    // 아직 시작 안 한 앞으로의 루틴에 든 이 운동도 무게를 다시 맞춘다.
    for (final p in myPlans.where((p) => !p.date.isBefore(today) && !p.isFinished && !p.isStarted && p.exercises.any((e) => e.exerciseId == exerciseId))) {
      _rebalance(p);
    }
    await _save();
  }

  /// 술자리 배율을 루틴에 반영(이미 곱해 둔 배율은 나눠서 되돌린 뒤 새 배율). 바뀌면 true.
  static bool syncAlcohol(DayPlan plan, AlcoholAdvice? a) {
    if (plan.isRest || plan.isFinished || plan.isStarted || plan.exercises.any((e) => e.anyCompleted)) return false;
    final curV = plan.alcVolume <= 0 ? 1.0 : plan.alcVolume;
    // 컨디션 카드에서 시간을 직접 정해 적용한 날은 세트 수(시간)를 그대로 두고 무게만.
    final wantV = plan.budgetMinutes != null ? curV : a?.volume ?? 1.0;
    final wantL = a?.load ?? 1.0;
    final curL = plan.alcLoad <= 0 ? 1.0 : plan.alcLoad;
    if ((wantV - curV).abs() < 0.01 && (wantL - curL).abs() < 0.01) return false;
    final sameSets = plan.partnerName != null; // 파트너 날은 세트 수를 서로 맞춰 두므로 무게만
    for (final pe in plan.exercises) {
      if (pe.warmup || pe.cardio != null || pe.sets.isEmpty) continue;
      final ex = exerciseById(pe.exerciseId);
      if (ex == null) continue;
      if (ex.loadType == LoadType.cardio) {
        if (sameSets) continue;
        for (var i = 0; i < pe.sets.length; i++) {
          final s = pe.sets[i];
          pe.sets[i] = SetEntry(targetReps: max(5, (s.targetReps * wantV / curV).round()), targetWeight: s.targetWeight, level: s.level, speed: s.speed, extra: s.extra);
        }
        continue;
      }
      if (!sameSets) {
        final want = max(2, (pe.sets.length * wantV / curV).round());
        while (pe.sets.length > want) {
          final top = pe.topSet.targetWeight;
          pe.sets.removeAt(pe.sets.first.targetWeight < top ? 0 : pe.sets.length - 1);
        }
        while (pe.sets.length < want) {
          final last = pe.sets.last;
          pe.sets.add(SetEntry(targetReps: last.targetReps, targetWeight: last.targetWeight, level: last.level, speed: last.speed));
        }
      }
      if ((wantL - curL).abs() >= 0.01) {
        for (var i = 0; i < pe.sets.length; i++) {
          final s = pe.sets[i];
          if (s.targetWeight <= 0) continue;
          pe.sets[i] = SetEntry(
              targetReps: s.targetReps,
              targetWeight: LoadEstimator.roundTo(ex.scaleLoad(s.targetWeight, wantL / curL), ex.loadType.increment),
              level: s.level,
              speed: s.speed,
              extra: s.extra);
        }
      }
    }
    plan.alcVolume = wantV;
    plan.alcLoad = wantL;
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    return true;
  }

  /// 컨디션 → 세트 배율(루틴 만들 때와 같은 기준).
  static double intensityForCondition(int? worst) => worst == null ? 1.0 : (worst <= 3 ? 0.8 : worst <= 5 ? 0.9 : 1.0);

  /// 파트너 날: 모두의 컨디션 중 가장 안 좋은 것에 맞춰 세트 수를 줄이거나 되돌린다.
  /// 모두의 앱이 같은 컨디션 목록으로 같은 계산을 하므로 루틴을 다시 보내지 않아도 세트 수가 같다.
  /// 무게는 각자 자기 컨디션 배율로 따로. 이미 시작한(세트를 체크한) 날은 건드리지 않는다.
  static bool groupIntensitySync(DayPlan plan, List<int> conditions) {
    if (plan.isFinished || plan.exercises.any((e) => e.anyCompleted)) return false;
    final target = intensityForCondition(conditions.isEmpty ? null : conditions.reduce(min));
    final current = plan.intensityFactor <= 0 ? 1.0 : plan.intensityFactor;
    if ((target - current).abs() < 0.01) return false;
    for (final pe in plan.exercises) {
      if (pe.warmup || pe.cardio != null) continue;
      final ex = exerciseById(pe.exerciseId);
      if (ex == null || ex.loadType == LoadType.cardio || pe.sets.isEmpty) continue;
      final want = max(2, (pe.sets.length * target / current).round());
      while (pe.sets.length > want) {
        // 램프업(가벼운 첫 세트)이 있으면 그것부터, 아니면 마지막 세트를 뺀다.
        final top = pe.topSet.targetWeight;
        pe.sets.removeAt(pe.sets.first.targetWeight < top ? 0 : pe.sets.length - 1);
      }
      while (pe.sets.length < want) {
        final last = pe.sets.last;
        pe.sets.add(SetEntry(targetReps: last.targetReps, targetWeight: last.targetWeight, level: last.level, speed: last.speed));
      }
    }
    plan.intensityFactor = target;
    plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
    return true;
  }

  /// 내 공개 ID (닉네임#1234). 로그인 전이면 null.
  String? get myHandle {
    if (!cloudSignedIn) return null;
    return makeHandle(currentUser?.name ?? '', CloudSync.instance.user!.uid);
  }

  /// 공개 ID(닉네임#1234) 또는 이메일로 파트너 요청. 상대가 수락해야 양쪽에 등록된다.
  Future<String> addPartner(String query) async {
    if (!cloudSignedIn) return '계정에 로그인해야 파트너를 추가할 수 있어요.';
    final link = await CloudSync.instance.lookup(query);
    if (link == null) return '"$query" 를 찾지 못했어요. 상대의 ID(닉네임#1234)를 정확히 입력하고, 상대가 앱에 로그인한 적이 있어야 합니다.';
    if (link.uid == CloudSync.instance.user!.uid) return '본인이에요.';
    final existing = _data.partners.where((p) => p.uid == link.uid).firstOrNull;
    if (existing != null && !existing.pending) return '이미 등록된 파트너예요.';
    try {
      await CloudSync.instance.sendPartnerRequest(link.uid, currentUser?.name ?? '');
    } catch (e) {
      return '요청을 보내지 못했어요: $e';
    }
    if (existing == null) _data.partners.add(link..pending = true);
    await _save();
    return '${link.display} 님에게 파트너 요청을 보냈어요. 상대가 수락하면 등록됩니다.';
  }

  /// 받은 파트너 요청에 답한다.
  Future<String> answerPartnerRequest(InboxItem item, {required bool accept}) async {
    if (!cloudSignedIn) return '로그인이 필요해요.';
    try {
      await CloudSync.instance.sendPartnerAnswer(item.fromUid, currentUser?.name ?? '', accept: accept);
      await CloudSync.instance.deleteInbox(item.id);
    } catch (e) {
      return '답장을 보내지 못했어요: $e';
    }
    inbox = inbox.where((i) => i.id != item.id).toList();
    if (accept) {
      final i = _data.partners.indexWhere((p) => p.uid == item.fromUid);
      if (i >= 0) {
        _data.partners[i].pending = false;
        _data.partners[i].name = item.fromName;
      } else {
        _data.partners.add(PartnerLink(uid: item.fromUid, name: item.fromName, handle: item.fromHandle));
      }
      await _save();
      watchChats();
      return '${item.fromName} 님과 파트너가 됐어요.';
    }
    notifyListeners();
    return '${item.fromName} 님의 요청을 거절했어요.';
  }

  Future<void> removePartner(String uid) async {
    _data.partners.removeWhere((p) => p.uid == uid);
    watchChats();
    await _save();
  }

  /// 파트너와 같이 할 루틴 생성 (요구: 두 사람의 부위·기구를 맞추고 무게는 각자).
  ///
  /// - 부위: 그날 두 사람 계획의 교집합. 없으면 내 부위(파트너는 따라옴).
  /// - 기구: 두 헬스장의 교집합(파트너 기구 정보가 있을 때).
  /// - 무게: 내 것은 내 이력, 파트너 것은 파트너 작업 중량 또는 파트너 스펙으로 추정.
  /// - 파트너 앱의 받은편지함에 같은 루틴을 보낸다(파트너는 자기 무게로 받음).
  /// [venue]: 운동 장소(내 헬스장 또는 파트너 헬스장). null이면 두 사람 헬스장의 공통 기구로.
  /// [prefetched]: 장소 고를 때 이미 받아온 파트너 정보(다시 받지 않는다).
  /// [onStep]: 진행 단계 문구(화면 표시용).
  /// 1:1 파트너 운동(그룹 운동의 한 명짜리).
  Future<String> generateJointSession(
    DateTime date,
    PartnerLink partner, {
    SharedVenue? venue,
    PartnerProfile? prefetched,
    void Function(String step)? onStep,
  }) {
    if (partner.pending) return Future.value('${partner.display} 님이 아직 요청을 수락하지 않았어요.');
    return generateGroupSession(
      date,
      [GroupMember(partner.uid, partner.name)],
      venue: venue,
      prefetched: prefetched == null ? null : {partner.uid: prefetched},
      onStep: onStep,
    );
  }

  /// 여러 사람(나 + [people])이 같은 루틴으로 운동한다. 모두의 그날 부위·기구·부상을 맞추고,
  /// 무게는 사람마다 따로 계산해 표시한다. 모든 사람 앱에 같은 루틴을 보낸다.
  Future<String> generateGroupSession(
    DateTime date,
    List<GroupMember> people, {
    SharedVenue? venue,
    Map<String, PartnerProfile>? prefetched,
    void Function(String step)? onStep,
  }) async {
    final u = currentUser;
    if (awakeningOn(date)) return '🔥 각성모드: 기간 동안은 나한테만 집중해요. 파트너 운동은 각성모드가 끝나고!';
    if (u == null || !cloudSignedIn) return '계정 로그인이 필요해요.';
    if (people.isEmpty) return '함께할 사람을 골라 주세요.';
    onStep?.call(people.length == 1 ? '파트너 정보 받는 중…' : '${people.length}명 정보 받는 중…');
    final profiles = <String, PartnerProfile>{};
    for (final m in people) {
      var pp = prefetched?[m.uid];
      if (pp == null) {
        try {
          pp = await CloudSync.instance.fetchPartner(m.uid);
        } on TimeoutException {
          return '연결이 느려서 ${m.name} 님 정보를 받지 못했어요. 잠시 뒤 다시 해주세요.';
        } catch (_) {}
      }
      if (pp == null) return '${m.name} 님의 정보를 아직 받을 수 없어요. 상대가 앱을 한 번 열면 됩니다.';
      profiles[m.uid] = pp;
    }
    final others = [for (final m in people) GroupMember(m.uid, profiles[m.uid]!.name)];
    for (final l in _data.partners) {
      final pp = profiles[l.uid];
      if (pp != null) l.name = pp.name;
    }
    final names = others.map((m) => m.name).join('·');
    onStep?.call('${people.length == 1 ? '두 사람' : '${people.length + 1}명'} 일정·기구로 루틴 맞추는 중…');

    final d = dateOnly(date);
    final key = dateKey(d);
    final mine = planOn(d);
    if (mine != null && mine.isFinished) return '그날 운동은 이미 완료했어요.';
    final myFocus = (mine != null && !mine.isRest) ? mine.focus : (await regenerateDay(d))?.focus ?? const <MuscleGroup>[];
    // 모두의 그날 부위가 겹치는 곳. 누군가와 전혀 안 겹치면 그 사람은 건너뛰고 맞춘다.
    // 유산소는 상대 쪽에 '부위'가 아니라 마무리 운동으로만 붙어 있는 경우가 많아 교집합에서 빼고,
    // 모두 유산소를 원하면(프로필) 누구 하나라도 그날 유산소가 있을 때 그대로 둔다.
    final everyoneCardio = u.includeCardio && profiles.values.every((pp) => pp.profile.includeCardio);
    var wantCardio = myFocus.contains(MuscleGroup.cardio);
    var groups = [for (final g in myFocus) if (g != MuscleGroup.cardio) g];
    final skipped = <String>[];
    for (final m in others) {
      final theirsAll = profiles[m.uid]!.planFocus[key] ?? const <MuscleGroup>[];
      if (theirsAll.contains(MuscleGroup.cardio)) wantCardio = true;
      final theirs = [for (final g in theirsAll) if (g != MuscleGroup.cardio) g];
      if (theirs.isEmpty) continue;
      final both = groups.where(theirs.contains).toList();
      if (both.isEmpty) {
        skipped.add(m.name);
      } else {
        groups = both;
      }
    }
    if (groups.isEmpty) groups = [for (final g in myFocus) if (g != MuscleGroup.cardio) g];
    if (wantCardio && everyoneCardio) groups.add(MuscleGroup.cardio);
    if (groups.isEmpty) groups = List.of(myFocus);
    var note = '공통 부위 ${focusTitle(groups)}로 맞췄어요.';
    if (skipped.isNotEmpty) note += ' (${skipped.join('·')} 님과는 겹치는 부위가 없어 이 부위로 맞췄어요)';

    final myUid = CloudSync.instance.user!.uid;
    Set<EquipmentType> available;
    if (venue != null && venue.owner == myUid && gymById(venue.gymId) != null) {
      available = {EquipmentType.bodyweight, ...gymById(venue.gymId)!.availableTypes};
    } else if (venue != null) {
      available = {EquipmentType.bodyweight, ...venue.types};
    } else {
      available = availableFor(planOn(d));
      for (final pp in profiles.values) {
        if (pp.available.isNotEmpty) available = available.where(pp.available.contains).toSet();
      }
      available.add(EquipmentType.bodyweight);
    }

    final all = profiles.values.toList();
    final minutes = all.fold<int>(u.sessionMinutes, (a, pp) => min(a, pp.profile.sessionMinutes));
    final hints = _groupHints(d, all);
    // 컨디션: 내 무게는 내 컨디션 배율, 세트 수는 함께 하는 사람 중 가장 안 좋은 컨디션에 맞춘다.
    final conds = [?mine?.condition, for (final pp in all) ?pp.dayCondition[key]];
    final worst = conds.isEmpty ? null : conds.reduce(min);
    final intensity = min(mine?.intensityFactor ?? 1.0, worst == null ? 1.0 : (worst <= 3 ? 0.8 : worst <= 5 ? 0.9 : 1.0));
    final venueMachines = venue == null
        ? machinesForPlan(mine)
        : (venue.owner == myUid && gymById(venue.gymId) != null)
            ? machinesForGym(gymById(venue.gymId))
            : machinesForList(venue.equipment);
    final exercises = SessionGenerator(SessionRequest(
      groups: groups,
      available: available,
      progress: progress,
      profile: u,
      minutesBudget: minutes,
      now: d,
      equipmentMax: equipmentMax,
      equipmentStep: equipmentStep,
      machines: venueMachines,
      seed: d.millisecondsSinceEpoch ~/ 86400000 + 7,
      extraInjuries: {for (final pp in all) ...pp.profile.injuries}, // 누구라도 다친 부위는 뺀다
      cardioOverride: everyoneCardio, // 모두 원할 때만 유산소
      // 모두가 최근에 한 운동은 피하고, 모두가 오래 안 한 운동·좋아하는 운동을 먼저.
      avoidIds: hints.avoid,
      lastDayIds: hints.lastDay,
      lastDone: hints.lastDone,
      prefOverride: hints.pref,
      tooHeavyIds: {for (final pp in all) ..._barTooHeavyFor(pp, available)},
      intensityFactor: intensity,
      loadFactor: mine?.condition != null ? mine!.loadFactor : 1.0,
    )).generate();
    if (exercises.isEmpty) return '모두에게 공통으로 있는 기구로 만들 수 있는 운동이 없어요.';

    final weights = <String, Map<String, double>>{};
    for (final m in others) {
      weights[m.uid] = _memberWeightsFor(profiles[m.uid]!, exercises);
    }
    final title = '${focusTitle(groups)} · $names와 함께';
    final plan = DayPlan(
      id: mine?.id ?? newId(),
      userId: u.id,
      date: d,
      kind: DayKind.workout,
      focus: groups,
      exercises: exercises,
      estimatedMinutes: SessionGenerator.estimateMinutes(exercises),
      intensityFactor: intensity,
      loadFactor: mine?.condition != null ? mine!.loadFactor : 1.0,
      condition: mine?.condition,
      title: title,
      partnerName: names,
      partnerWeights: Map.of(weights[others.first.uid]!),
      members: others,
      memberWeights: weights,
    );
    if (venue != null) {
      _applyVenue(plan, venue);
    } else if (mine != null) {
      _copyVenue(mine, plan);
    }
    plan.jointAt = DateTime.now().toUtc();
    final focusChanged = mine == null || !_sameGroups(mine.focus, groups);
    if (mine != null) _data.plans.remove(mine);
    _data.plans.add(plan);
    await _save();
    onStep?.call('$names 님에게 보내는 중…');
    final where = venue == null ? '' : ' · 장소: ${venue.name}';
    final failed = await _sendToMembers(plan);
    // 이후 날짜 재배치는 화면을 붙잡지 않고 뒤에서 한다.
    if (focusChanged) unawaited(rebalanceAround(d));
    if (failed.length == others.length) return '$note 보내기는 실패했어요(네트워크). 잠시 뒤 다시 해주세요.';
    if (failed.isNotEmpty) return '$note$where ${failed.join('·')} 님에게는 아직 못 보냈어요(연결이 느림, 뒤에서 계속 보내요).';
    return '$note$where $names 님 앱에도 같은 루틴을 보냈어요.';
  }

  /// 그 사람에게 빈 바조차 무거울 것 같은 바벨 운동(그 사람 기록이 없는 것만).
  Set<String> _barTooHeavyFor(PartnerProfile pp, Set<EquipmentType> available) {
    final est = LoadEstimator(pp.profile);
    return {
      for (final ex in exerciseCatalog)
        if (ex.loadType == LoadType.barbell && pp.weightFor(ex.id, null) == null && est.barTooHeavy(ex, available)) ex.id,
    };
  }

  /// 함께 운동하는 사람의 운동별 무게(그 사람 기록 → 같은 기구 기록 → 스펙으로 추정).
  Map<String, double> _memberWeightsFor(PartnerProfile pp, List<PlannedExercise> exercises) {
    final est = LoadEstimator(pp.profile);
    return {
      for (final pe in exercises)
        if (exerciseById(pe.exerciseId) case final ex?)
          pe.exerciseId: pp.weightFor(pe.exerciseId, pe.equipmentType.weightKey(pe.machine)) ?? est.initialWeight(ex, pe.sets.isEmpty ? 10 : pe.topSet.targetReps),
    };
  }

  /// 함께 할 루틴을 짤 때 쓰는 모두의 기록: 최근에 한 운동(피하기), 마지막 수행일, 선호도 평균.
  ({Set<String> avoid, Set<String> lastDay, Map<String, DateTime> lastDone, Map<String, double> pref}) _groupHints(
      DateTime d, List<PartnerProfile> people) {
    final avoid = <String>{..._neighborIds(d)};
    final lastDay = <String>{};
    final mineBefore = myPlans.where((p) => !p.isRest && !p.skipped && p.date.isBefore(d) && p.exercises.any((e) => !e.warmup)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    if (mineBefore.isNotEmpty) lastDay.addAll([for (final e in mineBefore.first.exercises) if (!e.warmup) e.exerciseId]);
    final lastDone = <String, DateTime>{};
    void seen(String id, DateTime at) {
      final cur = lastDone[id];
      if (cur == null || at.isAfter(cur)) lastDone[id] = at;
    }
    for (final pp in people) {
      final before = pp.plans.values.where((p) => p.date.isBefore(d) && p.exercises.isNotEmpty).toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      for (final p in before.take(2)) {
        avoid.addAll(p.exercises.map((e) => e.exerciseId));
      }
      if (before.isNotEmpty) lastDay.addAll(before.first.exercises.map((e) => e.exerciseId));
      for (final p in before) {
        for (final e in p.exercises) {
          if (p.finished || e.sets.any((s) => s.done)) seen(e.exerciseId, p.date);
        }
      }
      for (final e in pp.lastDone.entries) {
        seen(e.key, e.value);
      }
    }
    final u = currentUser;
    final prefs = [u?.exercisePref ?? const <String, double>{}, for (final pp in people) pp.exercisePref];
    return (avoid: avoid, lastDay: lastDay, lastDone: lastDone, pref: groupPref(prefs));
  }

  /// 여러 사람의 운동 선호를 합친다: 기본은 평균, 누군가 확실히 싫어하면(-2 이하) 그 사람 점수를 따른다.
  static Map<String, double> groupPref(List<Map<String, double>> prefs) {
    if (prefs.isEmpty) return const {};
    final ids = {for (final m in prefs) ...m.keys};
    return {
      for (final id in ids)
        id: () {
          final vals = [for (final m in prefs) m[id] ?? 0.0];
          final avg = vals.reduce((a, b) => a + b) / vals.length;
          final lo = vals.reduce(min);
          return lo <= -2 ? min(avg, lo) : avg;
        }(),
    };
  }

  /// 그 날 함께 운동하는 사람들(나 제외). 예전 1:1 파트너 날은 파트너 목록에서 찾는다.
  List<GroupMember> membersOf(DayPlan? p) {
    if (p == null) return const [];
    if (p.members.isNotEmpty) return p.members;
    if (p.partnerName == null) return const [];
    final link = _data.partners.where((l) => l.name == p.partnerName && !l.pending).firstOrNull;
    return link == null ? const [] : [GroupMember(link.uid, link.name)];
  }

  bool _isMember(DayPlan p, String uid, String name) => membersOf(p).any((m) => m.uid == uid) || p.partnerName == name;

  /// 그 날 멤버 모두에게 루틴을 보낸다. 못 보낸 사람 이름 목록을 돌려준다.
  Future<List<String>> _sendToMembers(DayPlan plan) async {
    final others = membersOf(plan);
    final me = CloudSync.instance.user;
    if (others.isEmpty || me == null) return const [];
    final group = [GroupMember(me.uid, currentUser?.name ?? ''), ...others];
    final code = encodeRoutine(plan, from: currentUser?.name, venue: venueOf(plan), at: plan.jointAt, group: group);
    final failed = <String>[];
    await Future.wait([
      for (final m in others)
        CloudSync.instance
            .sendJointRoutine(toUid: m.uid, date: plan.date, code: code, title: plan.title ?? '파트너 루틴', fromName: currentUser?.name ?? '')
            .timeout(const Duration(seconds: 8))
            .catchError((_) => failed.add(m.name)),
    ]);
    return failed;
  }

  /// 루틴 가져오기 + 파트너 무게 붙이기 (알림·수락 전송 없음). 자동 동기화에 쓴다.
  Future<DayPlan?> _applyJointSilently(InboxItem item) async {
    final before = planOn(dateOnly(item.date!));
    final beforeFocus = before == null || before.isRest ? const <MuscleGroup>[] : before.focus;
    final plan = await importRoutine(item.code!, item.date!);
    if (plan == null) return null;
    final shared = decodeRoutine(item.code!);
    final myUid = CloudSync.instance.user?.uid;
    // 그룹이면 보낸 사람이 담아 보낸 참가자 전원(나 빼고), 1:1이면 보낸 사람.
    final others = (shared?.group.isNotEmpty ?? false)
        ? [for (final m in shared!.group) if (m.uid != myUid) m]
        : [GroupMember(item.fromUid, item.fromName)];
    plan.members
      ..clear()
      ..addAll(others);
    plan.partnerName = others.map((m) => m.name).join('·');
    plan.title = '${(plan.title ?? '').split(' · ').first} · ${plan.partnerName}와 함께';
    plan.jointAt = shared?.at ?? DateTime.now().toUtc();
    if (!_sameGroups(beforeFocus, plan.focus)) await rebalanceAround(plan.date);
    for (final m in others) {
      try {
        final pp = await CloudSync.instance.fetchPartner(m.uid);
        if (pp == null) continue;
        plan.memberWeights[m.uid] = _memberWeightsFor(pp, plan.exercises);
      } catch (_) {}
    }
    final first = plan.memberWeights[others.first.uid];
    if (first != null) {
      plan.partnerWeights
        ..clear()
        ..addAll(first);
    }
    await _save();
    try {
      await CloudSync.instance.deleteInbox(item.id);
    } catch (_) {}
    return plan;
  }

  /// 받은편지함의 루틴을 내 계획으로 적용(무게는 내 기준, 파트너 무게는 보낸 사람 기준).
  /// 적용하면 보낸 사람에게 "수락됨"이 전달된다.
  Future<String> applyInbox(InboxItem item) async {
    if (item.code == null || item.date == null) return '루틴 정보가 없어요.';
    final plan = await _applyJointSilently(item);
    if (plan != null) {
      try {
        await CloudSync.instance.sendJointAccepted(item.fromUid, item.date!, currentUser?.name ?? '');
      } catch (_) {}
    }
    try {
      await CloudSync.instance.deleteInbox(item.id);
    } catch (_) {}
    inbox = inbox.where((i) => i.id != item.id).toList();
    notifyListeners();
    return plan == null ? '루틴을 읽지 못했어요.' : '${item.date!.month}/${item.date!.day} ${item.fromName} 님과의 루틴을 넣었어요.';
  }

  static bool _sameGroups(List<MuscleGroup> a, List<MuscleGroup> b) =>
      a.length == b.length && a.toSet().containsAll(b);

  /// 내 컨디션을 입력했다고 함께 하는 사람들에게 알린다(그 사람들 앱이 컨디션·무게 표시를 바로 새로 읽음).
  Future<void> _pingCondition(DayPlan plan) async {
    final others = membersOf(plan);
    final me = CloudSync.instance.user;
    if (others.isEmpty || me == null) return;
    final group = [GroupMember(me.uid, currentUser?.name ?? ''), ...others];
    final code = encodeRoutine(plan, from: currentUser?.name, venue: venueOf(plan), at: plan.jointAt, group: group);
    await Future.wait([
      for (final m in others)
        CloudSync.instance
            .sendConditionPing(toUid: m.uid, date: plan.date, code: code, fromName: currentUser?.name ?? '')
            .timeout(const Duration(seconds: 8))
            .catchError((_) {}),
    ]);
  }

  // ───────── 파트너 루틴 운동 바꾸기 제안 ─────────

  /// 함께 하는 사람이 보낸 운동 바꾸기 제안(아직 답하지 않은 것). 화면에 바로 수락/거절 창을 띄운다.
  List<InboxItem> swapProposals = [];

  /// 운동 바꾸기를 함께 하는 사람들에게 제안한다(내 루틴은 바로 바뀜).
  Future<void> _proposeSwap(DayPlan plan, String fromEx, String toEx) async {
    final others = membersOf(plan);
    final me = CloudSync.instance.user;
    if (others.isEmpty || me == null) return;
    final group = [GroupMember(me.uid, currentUser?.name ?? ''), ...others];
    final code = encodeRoutine(plan, from: currentUser?.name, venue: venueOf(plan), at: plan.jointAt, group: group);
    await Future.wait([
      for (final m in others)
        CloudSync.instance
            .sendSwapProposal(
                toUid: m.uid, date: plan.date, code: code, title: plan.title ?? '파트너 루틴', fromName: currentUser?.name ?? '', fromEx: fromEx, toEx: toEx)
            .timeout(const Duration(seconds: 8))
            .catchError((_) {}),
    ]);
  }

  /// 운동 바꾸기 제안에 답한다. 수락: 나도 바꾼다. 거절: 바꾼 운동은 '나만 빼기'로 두고 원래 운동을 나만 한다.
  Future<String> answerSwap(InboxItem item, {required bool accept}) async {
    swapProposals = swapProposals.where((i) => i.id != item.id).toList();
    final plan = item.date == null ? null : planOn(item.date!);
    final fromEx = item.fromEx, toEx = item.toEx;
    final to = toEx == null ? null : exerciseById(toEx);
    final u = currentUser;
    var result = '';
    if (plan != null && u != null && to != null && !plan.isFinished) {
      final idx = plan.exercises.indexWhere((e) => !e.personal && !e.warmup && e.exerciseId == fromEx);
      if (idx >= 0 && !plan.exercises.any((e) => !e.personal && e.exerciseId == toEx)) {
        final old = plan.exercises[idx];
        final next = _planSingle(to, u, plan)..pinned = old.pinned;
        if (accept) {
          plan.exercises[idx] = next;
          result = '${to.name}(으)로 바꿨어요.';
        } else {
          // 공유 루틴 구조는 맞추고(바뀐 운동은 '나만 빼기'), 원래 운동은 나만 하는 운동으로 남긴다.
          plan.exercises[idx] = next..skipMine = true;
          plan.exercises.insert(idx + 1, old.copyWith(personal: true, note: '나는 원래 운동으로 · ${old.note ?? ''}'.trim()));
          result = '나는 ${exerciseById(fromEx ?? '')?.name ?? '원래 운동'} 그대로 해요.';
        }
        plan.estimatedMinutes = SessionGenerator.estimateMinutes(plan.exercises);
        // 제안에 답한 것도 선호도로 배운다(수락: 새 운동 +, 거절: 원래 운동 +).
        if (fromEx != null) {
          _bumpPref(u, accept ? to.id : fromEx, 0.5);
          _bumpPref(u, accept ? fromEx : to.id, -0.5);
        }
        plan.jointAt = (item.code == null ? null : decodeRoutine(item.code!)?.at) ?? DateTime.now().toUtc();
        _markCustom(plan);
        await _save();
      }
    }
    try {
      if (item.date != null && fromEx != null && toEx != null) {
        await CloudSync.instance.sendSwapAnswer(item.fromUid, item.date!, u?.name ?? '', accept: accept, fromEx: fromEx, toEx: toEx);
      }
    } catch (_) {}
    try {
      await CloudSync.instance.deleteInbox(item.id);
    } catch (_) {}
    notifyListeners();
    return result;
  }

  /// 파트너 운동일의 루틴이 바뀌면(운동 교체·부위 변경·AI 적용 등) 파트너에게 다시 보낸다.
  /// 상대 앱은 아직 시작 전이면 자동으로 같은 루틴으로 맞춘다.
  Future<void> resyncPartnerDay(DayPlan plan) async {
    if (plan.partnerName == null || !cloudSignedIn) return;
    if (membersOf(plan).isEmpty) return;
    plan.jointAt = DateTime.now().toUtc();
    await _save();
    await _sendToMembers(plan);
  }

  /// 날짜의 계획을 삭제한다(과거·완료 포함). 완료 기록도 함께 사라진다.
  Future<void> deletePlan(DateTime date) async {
    final p = planOn(date);
    if (p == null) return;
    if (_awakenBlocks(date, '루틴을 지울')) return;
    _data.plans.remove(p);
    if (_progressRank(p) >= 2) _data.deleted['${p.userId}|${dateKey(p.date)}'] = DateTime.now();
    await _save();
  }

  // ───────── 백업(세이브 슬롯) ─────────

  List<BackupInfo> backups = const [];

  Future<void> refreshBackups() async {
    if (!cloudSignedIn) return;
    try {
      backups = await CloudSync.instance.listBackups();
      notifyListeners();
    } catch (_) {}
  }

  /// 지금 기록을 백업 슬롯에 저장(게임의 '저장하기').
  Future<BackupInfo?> saveBackup({String? label}) async {
    if (!cloudSignedIn) return null;
    final now = DateTime.now();
    final info = await CloudSync.instance.saveBackup(
      _data,
      label: (label == null || label.trim().isEmpty)
          ? '${now.month}/${now.day} ${now.hour}:${now.minute.toString().padLeft(2, '0')} 직접 저장'
          : label.trim(),
    );
    await refreshBackups();
    return info;
  }

  /// 하루 한 번, 앱을 열고 클라우드를 받은 직후 자동 저장(다른 자동 처리보다 먼저).
  Future<void> _autoBackupDaily() async {
    try {
      final list = await CloudSync.instance.listBackups();
      backups = list;
      final t = DateTime.now();
      if (list.any((b) => b.auto && dateKey(b.at) == dateKey(t))) return;
      if (_data.isEmpty) return;
      await CloudSync.instance.saveBackup(_data, label: '자동 저장 ${t.month}/${t.day}', auto: true);
      backups = await CloudSync.instance.listBackups();
    } catch (_) {}
  }

  /// 백업 슬롯 불러오기(게임의 '불러오기'). 지금 상태는 먼저 자동 저장해 둔다.
  /// 불러온 뒤에도 다른 기기에서 한 운동 기록은 합쳐서 지킨다.
  Future<bool> restoreBackup(BackupInfo b) async {
    if (!cloudSignedIn) return false;
    final data = await CloudSync.instance.loadBackup(b.id);
    if (data == null) return false;
    await CloudSync.instance.saveBackup(_data, label: '불러오기 전 자동 저장', auto: true);
    // 불러온 내용이 이기도록 헬스장·프로필 수정 시각을 지금으로, 지운 표시는 비운다.
    final now = DateTime.now();
    data.deleted.removeWhere((k, _) => k.startsWith('gym:') || k.startsWith('profile:'));
    for (final g in data.gyms) {
      data.editedAt['gym:${g.id}'] = now;
    }
    for (final p in data.profiles) {
      data.editedAt['profile:${p.id}'] = now;
    }
    for (final e in _data.deleted.entries) {
      if (!e.key.startsWith('gym:') && !e.key.startsWith('profile:')) data.deleted.putIfAbsent(e.key, () => e.value);
    }
    final aw = _awakenSnapshot();
    _data = data;
    _ensureProfileForAccount();
    _restoreAwaken(aw);
    _authed = currentUser != null;
    _data.updatedAt = now;
    _snapshotEntities();
    await _store.save(_data);
    notifyListeners();
    await _pushNow();
    await refreshBackups();
    return true;
  }

  Future<void> deleteBackup(BackupInfo b) async {
    try {
      await CloudSync.instance.deleteBackup(b.id);
    } catch (_) {}
    await refreshBackups();
  }

  /// 파트너 운동일 해제: 그날을 혼자 하는 루틴으로 되돌린다.
  Future<void> clearPartnerDay(DateTime date) async {
    final p = planOn(date);
    if (p == null || p.isFinished) return;
    final gymId = _ownGymIdOf(p);
    _data.plans.remove(p);
    // 혼자 하는 루틴으로 돌려도 그 날 가기로 한 헬스장은 그대로.
    await regenerateDay(date, gymId: gymId);
    // 파트너 날이 빠졌으니 앞뒤 날짜도 다시 맞춘다.
    await rebalanceAround(date);
  }

  Future<void> dismissInbox(InboxItem item) async {
    try {
      await CloudSync.instance.deleteInbox(item.id);
    } catch (_) {}
    inbox = inbox.where((i) => i.id != item.id).toList();
    notifyListeners();
  }

  // ───────── 루틴 공유 (코드) ─────────

  String shareCode(DayPlan plan) => encodeRoutine(plan, from: currentUser?.name);

  /// 친구에게 루틴을 채팅으로 바로 보낸다. 받은 쪽은 말풍선이나 '받은 루틴'에서 바로 불러온다.
  Future<void> shareRoutineTo(PartnerLink friend, DayPlan plan) async {
    if (!cloudSignedIn) throw StateError('계정에 로그인해야 보낼 수 있어요.');
    final me = CloudSync.instance.user!.uid;
    final n = plan.exercises.where((e) => !e.personal).length;
    await CloudSync.instance.sendChat(
      chatPairId(me, friend.uid),
      text: '📋 루틴 공유: ${plan.displayTitle} · $n개 운동',
      code: shareCode(plan),
      fromName: currentUser?.name,
    );
  }

  /// 루틴 코드를 [date]에 넣을 때 그 날 헬스장에 없는 기구 종류(불러오기 전에 추가할지 묻는다).
  /// 파트너 운동처럼 장소가 정해진 루틴이나 다른 곳에서 운동하는 날은 묻지 않는다.
  (Gym?, List<EquipmentType>) missingEquipmentFor(String code, DateTime date) {
    final shared = decodeRoutine(code);
    if (shared == null || shared.venue != null) return (null, const []);
    final existing = planOn(dateOnly(date));
    if (existing != null && existing.atOtherGym) return (null, const []);
    final gym = existing == null ? activeGym : gymOf(existing);
    if (gym == null) return (null, const []);
    final available = gym.availableTypes;
    final out = <EquipmentType>[];
    for (final item in shared.items) {
      final ex = exerciseById(item.exerciseId);
      if (ex == null || ex.canDoWith(available)) continue;
      final t = item.equipment != null && ex.equipment.contains(item.equipment) ? item.equipment! : ex.equipment.first;
      if (t != EquipmentType.bodyweight && !out.contains(t)) out.add(t);
    }
    return (gym, out);
  }

  /// 친구 프로필에서 본 루틴(기록/예정)을 내 날짜로 가져온다.
  Future<DayPlan?> importPartnerPlan(PartnerPlan p, String fromName, DateTime date) =>
      importRoutine(encodePartnerPlan(p, from: fromName), date);

  /// 친구들이 채팅으로 보내준 루틴(최신순). 친구마다 최근 메시지만 훑는다.
  Future<List<(PartnerLink, ChatMessage, SharedRoutine)>> receivedRoutines() async {
    if (!cloudSignedIn) return const [];
    final me = CloudSync.instance.user!.uid;
    final out = <(PartnerLink, ChatMessage, SharedRoutine)>[];
    await Future.wait([
      for (final f in partners.where((p) => !p.pending))
        CloudSync.instance.recentRoutineMessages(chatPairId(me, f.uid)).then((ms) {
          for (final m in ms) {
            if (m.fromUid == me) continue;
            final r = decodeRoutine(m.code!);
            if (r != null) out.add((f, m, r));
          }
        }).catchError((_) {}),
    ]);
    out.sort((a, b) => b.$2.at.compareTo(a.$2.at));
    return out;
  }

  /// 공유 코드를 특정 날짜의 계획으로 가져온다. 운동·세트·횟수는 그대로,
  /// 무게는 내 이력/신체 스펙으로 다시 계산하고, 기구는 내 헬스장에 맞춘다.
  /// 코드가 잘못됐거나 그날이 이미 완료됐으면 null.
  /// 루틴을 가져올 수 있는 내 지난 운동일(최근순). 실제로 한 날을 우선으로 보여준다.
  List<DayPlan> pastRoutines({int days = 60}) {
    final t = today;
    final from = t.subtract(Duration(days: days));
    return myPlans
        .where((p) => !p.isRest && !p.skipped && p.date.isBefore(t) && !p.date.isBefore(from)
            && p.exercises.any((e) => !e.warmup))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  /// 지난 날 [source]의 루틴을 [date]에 그대로 넣는다(운동·순서·세트·횟수·무게·장소).
  /// 실제로 한 날이면 그때 한 횟수·무게를, 아니면 계획했던 값을 목표로 쓴다.
  /// 파트너 날이면 함께하는 사람 정보는 유지하고 루틴만 바꿔 다시 보낸다.
  Future<DayPlan?> copyRoutineFrom(DayPlan source, DateTime date) async {
    final u = currentUser;
    if (u == null) return null;
    final d = dateOnly(date);
    final existing = planOn(d);
    if (existing != null && existing.isFinished) return null;
    if (_awakenBlocks(d, '다른 루틴으로 바꿀')) return null;
    final did = source.isFinished || source.exercises.any((e) => e.anyCompleted);
    final exercises = <PlannedExercise>[
      for (final e in source.exercises)
          PlannedExercise(
            exerciseId: e.exerciseId,
            equipmentType: e.equipmentType,
            restSeconds: e.restSeconds,
            groupOverride: e.groupOverride,
            warmup: e.warmup,
            oneSide: e.oneSide,
            sets: [
              for (final s in e.sets)
                if (!s.extra || s.completed)
                  SetEntry(
                    targetReps: did && s.completed ? s.effectiveReps : s.targetReps,
                    targetWeight: did && s.completed ? s.effectiveWeight : s.targetWeight,
                    level: did && s.completed ? s.effectiveLevel : s.level,
                    speed: did && s.completed ? s.effectiveSpeed : s.speed,
                  ),
            ],
            note: '${source.date.month}/${source.date.day} 루틴 그대로',
          )
            ..grip = e.grip
            ..gearPct = e.gearPct
            ..superset = e.superset,
    ]..removeWhere((e) => e.sets.isEmpty);
    if (exercises.isEmpty) return null;
    final title = '${source.displayTitle.split(' · ').first} (${source.date.month}/${source.date.day} 복사)';
    final plan = DayPlan(
      id: existing?.id ?? newId(),
      userId: u.id,
      date: d,
      kind: DayKind.workout,
      focus: List.of(source.focus),
      exercises: exercises,
      estimatedMinutes: SessionGenerator.estimateMinutes(exercises),
      intensityFactor: existing?.intensityFactor ?? 1.0,
      loadFactor: existing?.loadFactor ?? 1.0,
      condition: existing?.condition,
      title: existing?.partnerName != null ? '$title · ${existing!.partnerName}와 함께' : title,
      members: List.of(existing?.members ?? const <GroupMember>[]),
      memberWeights: {...?existing?.memberWeights},
      partnerName: existing?.partnerName,
      partnerWeights: {...?existing?.partnerWeights},
    );
    // 장소: 파트너 날이면 그날 정한 곳, 아니면 그때 운동한 곳.
    if (existing != null && existing.partnerName != null) {
      _copyVenue(existing, plan);
    } else {
      _copyVenue(source, plan);
    }
    plan.custom = true;
    if (existing != null) _data.plans.remove(existing);
    _data.plans.add(plan);
    await _save();
    if (plan.partnerName != null) await resyncPartnerDay(plan);
    await _rebalanceIfFocusChanged(plan, existing?.isRest == false ? existing!.focus : const []);
    return plan;
  }

  Future<DayPlan?> importRoutine(String code, DateTime date) async {
    final u = currentUser;
    if (u == null) return null;
    final shared = decodeRoutine(code);
    if (shared == null) return null;
    final d = dateOnly(date);
    if (_awakenBlocks(d, '다른 루틴으로 바꿀')) return null;
    final existing = planOn(d);
    if (existing != null && existing.isFinished) return null;

    final est = LoadEstimator(u);
    final myUid = cloudSignedIn ? CloudSync.instance.user!.uid : null;
    final v = shared.venue;
    final available = v == null
        ? availableFor(existing)
        : (v.owner == myUid && gymById(v.gymId) != null)
            ? gymById(v.gymId)!.availableTypes
            : {EquipmentType.bodyweight, ...v.types};
    final machinesHere = v == null
        ? machinesForPlan(existing)
        : (v.owner == myUid && gymById(v.gymId) != null)
            ? machinesForGym(gymById(v.gymId))
            : machinesForList(v.equipment);
    // 파트너 날에 이미 컨디션을 넣었으면, 루틴이 다시 와도 내 무게 배율은 그대로.
    final keepLoad = existing != null && existing.condition != null ? existing.loadFactor : 1.0;
    final exercises = <PlannedExercise>[];
    for (final item in shared.items) {
      final ex = exerciseById(item.exerciseId)!;
      final canDo = ex.canDoWith(available);
      final eq = canDo
          ? ex.pickEquipment(available)
          : (item.equipment ?? ex.equipment.first);
      final prog = progress[ex.id];
      final ms = machinesHere[eq] ?? const <String>[];
      final fav = currentUser?.machinePref[ex.id] ?? prog?.favoriteMachine;
      final machine = ms.length < 2 ? null : (fav != null && ms.contains(fav) ? fav : ms.first);
      final mw = machine == null ? null : prog?.machineWeights[eq.weightKey(machine)];
      var weight = (mw != null && mw > 0)
          ? mw
          : (prog != null && prog.workingWeight > 0)
              ? prog.workingWeight
              : est.initialWeight(ex, item.reps, maxWeightKg: equipmentMax[eq]);
      final step = equipmentStep[eq] ?? ex.loadType.increment;
      if (keepLoad != 1.0 && weight > 0 && step > 0) weight = max(step, LoadEstimator.roundTo(weight * keepLoad, step));
      final rule = restRules[ex.group]!;
      exercises.add(PlannedExercise(
        exerciseId: ex.id,
        equipmentType: eq,
        restSeconds: ex.compound ? rule.compoundRestSec : rule.isolationRestSec,
        sets: SessionGenerator.setScheme(ex, prog, item.sets, item.reps, weight, step),
        note: canDo ? '공유 루틴 · 무게는 내 기준' : '⚠ 우리 헬스장에 없는 기구 (${eq.label})',
        machine: machine,
      ));
    }
    final focus = shared.focus.isNotEmpty
        ? shared.focus
        : exercises.map((p) => exerciseById(p.exerciseId)!.group).toSet().toList();
    final plan = DayPlan(
      id: newId(),
      userId: u.id,
      date: d,
      kind: DayKind.workout,
      focus: focus,
      exercises: exercises,
      estimatedMinutes: SessionGenerator.estimateMinutes(exercises),
      title: '${shared.title.isEmpty ? '공유 루틴' : shared.title}${shared.from == null ? '' : ' (${shared.from} 공유)'}',
      loadFactor: keepLoad,
      condition: existing?.partnerName != null ? existing?.condition : null,
    );
    if (v != null) {
      _applyVenue(plan, v);
    } else if (existing != null) {
      _copyVenue(existing, plan);
    }
    if (shared.at != null) plan.jointAt = shared.at;
    // 파트너 날 동기화: 내가 따로 넣은 개인 운동은 유지한다.
    if (existing != null && existing.partnerName != null) {
      plan.exercises.addAll(existing.exercises.where((e) => e.personal));
      // 파트너가 루틴을 바꿔 보내와도 내가 '나만 빼기'·'고정'한 표시는 유지한다.
      for (final e in plan.exercises) {
        final old = existing.exercises.where((x) => x.exerciseId == e.exerciseId).firstOrNull;
        if (old == null) continue;
        e.skipMine = old.skipMine;
        e.pinned = old.pinned;
        if (old.machine != null && old.equipmentType == e.equipmentType) e.machine = old.machine;
      }
    }
    // 받은 루틴도 내 구역 순서(예: 하체 먼저)로.
    final sorted = SessionGenerator.sortSections(plan.exercises, u.sectionOrder);
    plan.exercises
      ..clear()
      ..addAll(sorted);
    if (existing != null) _data.plans.remove(existing);
    _data.plans.add(plan);
    await _save();
    return plan;
  }

  // ───────── 인바디 ─────────

  /// 신체 스펙 변경 후 아직 하지 않은 미래 계획의 무게를 다시 추정.
  Future<void> recalibrateFuture() async {
    final u = currentUser;
    if (u == null) return;
    final today = this.today;
    final future = myPlans.where((p) => !p.isFinished && !p.date.isBefore(today)).toList();
    if (future.isEmpty) return;
    final rest = manualRestDays;
    final from = future.first.date;
    final to = future.last.date;
    await generatePlans(from: from, to: to, restDays: rest);
  }

  // ───────── 통계 ─────────

  int get completedSessions => myPlans.where((p) => p.isFinished && !p.isRest).length;

  int get currentStreakWeeks {
    // 최근 주 단위로 완료 세션이 1개 이상인 주가 연속 몇 주인지.
    var weeks = 0;
    var cursor = today;
    while (true) {
      final start = cursor.subtract(Duration(days: cursor.weekday % 7)); // 일요일 시작
      final any = myPlans.any((p) =>
          p.isFinished &&
          !p.date.isBefore(start) &&
          p.date.isBefore(start.add(const Duration(days: 7))));
      if (!any) break;
      weeks++;
      cursor = start.subtract(const Duration(days: 1));
      if (weeks > 200) break;
    }
    return weeks;
  }
}


/// 연결된 친구 헬스장의 기구가 바뀌었다는 알림.
class GymUpdate {
  GymUpdate({required this.gym, required this.friendUid, required this.friendName, required this.remote});
  final Gym gym;
  final String friendUid;
  final String friendName;
  final PartnerGym remote;

  /// 바뀐 내용 요약: 추가·빠짐·설정 변경 개수.
  ({int added, int removed, int changed}) get diff {
    final mine = {for (final e in gym.equipment) e.id: equipmentSignature([e])};
    final theirs = {for (final e in remote.equipment) e.id: equipmentSignature([e])};
    return (
      added: theirs.keys.where((k) => !mine.containsKey(k)).length,
      removed: mine.keys.where((k) => !theirs.containsKey(k)).length,
      changed: theirs.keys.where((k) => mine.containsKey(k) && mine[k] != theirs[k]).length,
    );
  }

  String get summary {
    final d = diff;
    final parts = [
      if (d.added > 0) '추가 ${d.added}',
      if (d.removed > 0) '빠짐 ${d.removed}',
      if (d.changed > 0) '설정 변경 ${d.changed}',
    ];
    return parts.isEmpty ? '기구 정보 변경' : parts.join(' · ');
  }
}
