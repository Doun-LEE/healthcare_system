import '../data/catalog.dart';
import 'load_estimator.dart';
import '../models/models.dart';

/// 운동할 때 차는 보조 장비. 걸리는 운동은 무게를 조금 더 잡는다.
/// [protects] 부위가 주의 부위면 그 부위 주의 감량(60%)도 덜 한다.
enum Gear {
  belt('복압 벨트', 5, InjuryArea.lowerBack),
  straps('스트랩', 5, null),
  wristWraps('손목 보호대', 3, InjuryArea.wrist),
  kneeSleeves('무릎 보호대', 3, InjuryArea.knee),
  elbowSleeves('팔꿈치 보호대', 0, InjuryArea.elbow);

  const Gear(this.label, this.bonus, this.protects);
  final String label;

  /// 걸리는 운동에 더하는 무게(%).
  final int bonus;
  final InjuryArea? protects;

  static Gear? tryParse(String v) {
    for (final g in values) {
      if (g.name == v) return g;
    }
    return null;
  }
}

/// 보호 장비를 찬 주의 부위 운동은 주의 감량을 이만큼(%) 덜 한다(60% → 약 69%).
const int gearCautionEase = 15;

const Map<Gear, Set<String>> _gearExercises = {
  Gear.belt: {
    'deadlift', 'trap_deadlift', 'sumo_deadlift', 'rack_pull', 'rdl', 'bb_stiff_deadlift', 'good_morning',
    'bb_squat', 'front_squat', 'ssb_squat', 'sumo_squat', 'landmine_squat', 'hack_squat', 'reverse_hack',
    'pendulum_squat', 'v_squat', 'leg_press', 'h_leg_press', 'bb_row', 'tbar_row', 'tbar_row_m', 'landmine_row',
    'ohp', 'viking_press',
  },
  Gear.straps: {
    'deadlift', 'trap_deadlift', 'sumo_deadlift', 'rack_pull', 'rdl', 'bb_stiff_deadlift', 'db_stiff_deadlift',
    'single_leg_rdl', 'shrug', 'farmers_walk', 'bb_row', 'db_row', 'tbar_row', 'tbar_row_m', 'landmine_row',
    'meadows_row', 'incline_db_row', 'seated_row', 'seated_row_m', 'cs_row_m', 'high_row', 'low_row',
    'wide_seated_row', 'single_arm_cable_row', 'lat_pulldown', 'close_grip_pulldown', 'underhand_pulldown',
    'single_arm_pulldown', 'pullover_m',
  },
  Gear.wristWraps: {
    'bb_bench', 'incline_bb', 'decline_bb', 'db_bench', 'incline_db', 'ohp', 'smith_ohp', 'db_shoulder_press',
    'cgbp', 'front_squat',
  },
  Gear.kneeSleeves: {
    'bb_squat', 'front_squat', 'ssb_squat', 'hack_squat', 'reverse_hack', 'pendulum_squat', 'v_squat', 'belt_squat',
    'leg_press', 'h_leg_press', 'bulgarian', 'lunge', 'reverse_lunge', 'split_squat', 'goblet_squat', 'sumo_squat',
    'landmine_squat',
  },
  Gear.elbowSleeves: {},
};

/// 이 운동에 걸리는 장비(무게를 올리는 것만).
List<Gear> gearFor(Exercise ex, Set<Gear> worn) =>
    [for (final g in worn) if (g.bonus > 0 && (_gearExercises[g]?.contains(ex.id) ?? false)) g];

/// 이 운동에서 주의 감량을 덜어 주는 장비.
List<Gear> gearEasing(Exercise ex, Set<Gear> worn, Set<InjuryArea> cautions) {
  final hits = cautionHits(ex, cautions);
  return [for (final g in worn) if (g.protects != null && hits.contains(g.protects)) g];
}

/// 장비로 더하는 무게(%). 무게 쓰는 운동만, 보조 머신(어시스트)은 제외. 최대 25%.
int gearPct(Exercise ex, Set<Gear> worn, Set<InjuryArea> cautions) {
  if (worn.isEmpty || ex.assisted) return 0;
  if (ex.loadType == LoadType.cardio || ex.loadType == LoadType.bodyweight) return 0;
  var pct = gearFor(ex, worn).fold<int>(0, (a, g) => a + g.bonus);
  if (gearEasing(ex, worn, cautions).isNotEmpty) pct += gearCautionEase;
  return pct > 25 ? 25 : pct;
}

/// 메모용 한 줄. 예) "🛡 벨트·스트랩 +10%".
String? gearNote(Exercise ex, Set<Gear> worn, Set<InjuryArea> cautions) {
  final pct = gearPct(ex, worn, cautions);
  if (pct <= 0) return null;
  final names = {...gearFor(ex, worn), ...gearEasing(ex, worn, cautions)}.map((g) => g.label).join('·');
  return '🛡 $names +$pct%';
}

/// 장비 % [from] → [to]로 무게를 바꾼다. 기구 단위에 맞추되, %가 바뀌면 최소 한 칸은 움직인다
/// (핀 5kg 기구에서 30kg×1.05가 그대로 30kg가 되지 않게). 켰다 끄면 원래 무게로 돌아온다.
double gearScale(double w, int from, int to, double step) {
  if (w <= 0 || from == to) return w;
  if (step <= 0) return w * to / from;
  final r = LoadEstimator.roundTo(w * to / from, step);
  final moved = to > from ? (r > w ? r : w + step) : (r < w ? r : w - step);
  return moved < step ? step : moved;
}
