/// n분할 템플릿 (요구사항 5, 7).
///
/// 각 분할은 "하루에 어떤 부위를 묶는지"의 순환 리스트다.
/// 플래너가 운동일마다 다음 항목을 순서대로 배정한다.
library;

import '../models/models.dart';

class SplitDay {
  const SplitDay(this.title, this.groups);
  final String title;
  final List<MuscleGroup> groups;
}

class SplitTemplate {
  const SplitTemplate(this.days, this.name, this.description);
  final int days;
  final String name;
  final String description;

  List<SplitDay> get cycle => splitCycles[days]!;
}

const List<SplitTemplate> splitTemplates = [
  SplitTemplate(1, '무분할', '매 세션 전신. 주 2~3회 운동하는 사람에게 적합.'),
  SplitTemplate(2, '2분할', '상체 / 하체. 주 4회에 최적.'),
  SplitTemplate(3, '3분할', '밀기(가슴·어깨·삼두) / 당기기(등·이두) / 하체. 가장 대중적.'),
  SplitTemplate(4, '4분할', '가슴+삼두 / 등+이두 / 어깨+복근 / 하체.'),
  SplitTemplate(5, '5분할', '가슴 / 등 / 어깨 / 팔 / 하체. 부위별 고볼륨.'),
  SplitTemplate(6, '6분할', '밀기/당기기/하체 ×2. 주 6회 운동하는 상급자.'),
];

/// 세션 내 부위 순서는 큰 근육 → 작은 근육. 복근·유산소는 마지막.
const Map<int, List<SplitDay>> splitCycles = {
  1: [
    // 무분할은 매번 전신 하나. 부위 순서는 내 정보에서 정한 순서(groupRank)를 따른다.
    SplitDay('전신', [MuscleGroup.legs, MuscleGroup.chest, MuscleGroup.back, MuscleGroup.shoulder, MuscleGroup.arms, MuscleGroup.abs]),
  ],
  2: [
    SplitDay('상체', [MuscleGroup.chest, MuscleGroup.back, MuscleGroup.shoulder, MuscleGroup.arms]),
    SplitDay('하체·복근', [MuscleGroup.legs, MuscleGroup.abs]),
  ],
  3: [
    SplitDay('밀기 (가슴·어깨·삼두)', [MuscleGroup.chest, MuscleGroup.shoulder, MuscleGroup.arms]),
    SplitDay('당기기 (등·이두)', [MuscleGroup.back, MuscleGroup.arms, MuscleGroup.abs]),
    SplitDay('하체', [MuscleGroup.legs, MuscleGroup.abs]),
  ],
  4: [
    SplitDay('가슴·삼두', [MuscleGroup.chest, MuscleGroup.arms]),
    SplitDay('등·이두', [MuscleGroup.back, MuscleGroup.arms]),
    SplitDay('어깨·복근', [MuscleGroup.shoulder, MuscleGroup.abs]),
    SplitDay('하체', [MuscleGroup.legs]),
  ],
  5: [
    SplitDay('가슴', [MuscleGroup.chest, MuscleGroup.abs]),
    SplitDay('등', [MuscleGroup.back]),
    SplitDay('어깨', [MuscleGroup.shoulder, MuscleGroup.abs]),
    SplitDay('팔', [MuscleGroup.arms]),
    SplitDay('하체', [MuscleGroup.legs]),
  ],
  6: [
    SplitDay('밀기 A', [MuscleGroup.chest, MuscleGroup.shoulder, MuscleGroup.arms]),
    SplitDay('당기기 A', [MuscleGroup.back, MuscleGroup.arms]),
    SplitDay('하체 A', [MuscleGroup.legs, MuscleGroup.abs]),
    SplitDay('밀기 B', [MuscleGroup.shoulder, MuscleGroup.chest, MuscleGroup.arms]),
    SplitDay('당기기 B', [MuscleGroup.back, MuscleGroup.arms, MuscleGroup.abs]),
    SplitDay('하체 B', [MuscleGroup.legs]),
  ],
};

/// 이 사람이 도는 분할: 직접 정했으면 그 날들, 아니면 n분할 템플릿.
List<SplitDay> splitCycleOf(UserProfile u) {
  final base = u.splitCustom && u.customSplit.isNotEmpty
      ? [for (final d in u.customSplit) SplitDay(d.map((g) => g.label).join('·'), d)]
      : splitCycles[u.splitDays.clamp(1, 6)]!;
  if (!u.shoulderSplit) return base;
  // 어깨 나눠 하기: 등 날(가슴 없음)에 어깨가 없으면 등 바로 뒤에 붙인다(후면 어깨).
  return [
    for (final d in base)
      if (d.groups.contains(MuscleGroup.back) && !d.groups.contains(MuscleGroup.chest) && !d.groups.contains(MuscleGroup.shoulder))
        // 제목은 그대로(사이클 위치를 제목으로 찾으므로).
        SplitDay(d.title, [
          for (final g in d.groups) ...[g, if (g == MuscleGroup.back) MuscleGroup.shoulder],
        ])
      else
        d,
  ];
}

/// 어깨 나눠 하기를 켠 사람의 그 날 어깨 타깃: 가슴 날 전면·측면(프레스·레이즈), 등 날 후면. 둘 다 있거나 없으면 없음.
List<String> shoulderEmphasisFor(List<MuscleGroup> dayGroups, UserProfile u) {
  if (!u.shoulderSplit) return const [];
  final chest = dayGroups.contains(MuscleGroup.chest), back = dayGroups.contains(MuscleGroup.back);
  if (chest && !back) return const ['전면', '측면'];
  if (back && !chest) return const ['후면'];
  return const [];
}

/// '3분할' · '직접 4분할'.
String splitLabelOf(UserProfile u) => u.splitCustom && u.customSplit.isNotEmpty ? '직접 ${u.customSplit.length}분할' : '${u.splitDays}분할';

/// 4·5분할의 '팔' 날은 이두/삼두를 함께 다루므로 세부 타깃 힌트를 준다.
/// 세션 생성기가 arms를 뽑을 때 밀기 날엔 삼두, 당기기 날엔 이두를 우선한다.
List<String> armsEmphasisFor(List<MuscleGroup> dayGroups) {
  final chest = dayGroups.contains(MuscleGroup.chest), back = dayGroups.contains(MuscleGroup.back);
  if (chest && !back) return ['삼두'];
  // 등 날은 어깨를 붙여도(어깨 나눠 하기) 이두.
  if (back && !chest) return ['이두', '상완근'];
  if (dayGroups.contains(MuscleGroup.shoulder)) return ['삼두'];
  return [];
}
