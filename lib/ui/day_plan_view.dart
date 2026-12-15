import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../engine/training_style.dart';
import '../services/cloud_sync.dart';
import '../services/partner.dart';
import 'widgets/deload.dart';
import 'widgets/style_map.dart';
import '../data/catalog.dart';
import '../engine/gear.dart';
import '../engine/load_estimator.dart';
import '../engine/session_generator.dart';
import '../engine/set_advice.dart';
import '../engine/substitute.dart';
import '../engine/splits.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'app_theme.dart';
import 'chat_screen.dart';
import 'widgets/condition_card.dart';
import 'widgets/awaken.dart';
import 'widgets/drink_sheet.dart';
import 'widgets/marine_hero.dart';
import 'widgets/mascot.dart';
import 'widgets/equipment_look.dart';
import 'widgets/real_photos.dart';
import 'widgets/exercise_sheet.dart';
import 'widgets/rest_timer.dart';
import 'widgets/set_editor.dart';
import 'widgets/workout_card.dart';
import 'widgets/workout_photo_sheet.dart';
import '../services/workout_photo.dart';
import 'widgets/app_sheet.dart';
import 'widgets/plan_overview.dart';

/// 공유 코드 붙여넣기 → 해당 날짜로 가져오기. 오늘/달력 화면에서 공용.
Future<void> importRoutineDialog(BuildContext context, DateTime date) async {
  final state = context.read<AppState>();
  final c = TextEditingController();
  final clip = await Clipboard.getData('text/plain');
  if (clip?.text != null && clip!.text!.contains('FR1:')) c.text = clip.text!;
  if (!context.mounted) return;
  final code = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('루틴 불러오기'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('친구가 보낸 공유 코드(FR1:…)를 붙여넣으세요. 운동·세트·횟수는 그대로, 무게는 내 기준으로 바뀝니다.'),
          const SizedBox(height: 10),
          TextField(controller: c, maxLines: 4, autofocus: true, decoration: const InputDecoration(hintText: 'FR1:…')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('가져오기')),
      ],
    ),
  );
  if (code == null || code.trim().isEmpty || !context.mounted) return;
  final plan = await state.importRoutine(code, date);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(plan == null
        ? '코드를 읽지 못했어요. 전체를 그대로 붙여넣었는지 확인하세요.'
        : '${date.month}/${date.day}에 "${plan.title}" ${plan.exercises.length}개 운동을 넣었어요.'),
  ));
}

/// 그날의 부위를 바꾼다: 분할 템플릿의 다른 날을 고르거나 부위를 직접 선택.
/// "이후 날짜도 이어서 재배치"를 켜면 분할 순서가 그날부터 다시 이어진다.
Future<void> changeDayFocusDialog(BuildContext context, DayPlan plan) async {
  final state = context.read<AppState>();
  if (!await confirmRebuildIfStarted(context, plan)) return;
  if (!context.mounted) return;
  final user = state.currentUser;
  if (user == null) return;
  final cycle = splitCycleOf(user);
  final custom = <MuscleGroup>{...plan.focus};
  var shift = true;

  final result = await showAppSheet<(List<MuscleGroup>, String?, bool)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setSheet) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${plan.date.month}/${plan.date.day} 부위 바꾸기', style: Theme.of(c).textTheme.titleLarge),
            Text('예: 오늘이 하체 날인데 가슴을 하고 싶으면 "밀기"를 고르세요.',
                style: Theme.of(c).textTheme.bodySmall?.copyWith(color: Theme.of(c).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 10),
            Text('내 ${splitLabelOf(user)}의 날', style: Theme.of(c).textTheme.labelLarge),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final d in cycle)
                  ActionChip(
                    label: Text(d.title),
                    onPressed: () => Navigator.pop(c, (d.groups, d.title, shift)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text('또는 부위 직접 선택', style: Theme.of(c).textTheme.labelLarge),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final g in MuscleGroup.values)
                  FilterChip(
                    label: Text(g.label),
                    selected: custom.contains(g),
                    onSelected: (v) => setSheet(() => v ? custom.add(g) : custom.remove(g)),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: shift,
              title: const Text('이후 날짜도 이어서 재배치'),
              subtitle: const Text('분할 순서가 이 날부터 다시 이어집니다 (완료한 날은 그대로)'),
              onChanged: (v) => setSheet(() => shift = v),
            ),
            const SizedBox(height: 4),
            FilledButton(
              onPressed: custom.isEmpty ? null : () => Navigator.pop(c, (custom.toList(), null, shift)),
              child: const Text('선택한 부위로 다시 만들기'),
            ),
          ],
        ),
      ),
    ),
  );
  if (result == null || !context.mounted) return;
  final (groups, title, doShift) = result;
  await state.changeDayFocus(plan.date, groups, title: title, shiftFollowing: doShift);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${plan.date.month}/${plan.date.day} 루틴을 ${title ?? groups.map((g) => g.label).join('·')}(으)로 바꿨어요${doShift ? ' · 이후 날짜 재배치됨' : ''}.'),
    ));
  }
}

Future<void> shareRoutine(BuildContext context, DayPlan plan) async {
  final state = context.read<AppState>();
  final code = state.shareCode(plan);
  final text = '[FitRoutine] ${plan.displayTitle} · ${plan.exercises.length}개 운동\n'
      '앱에서 "루틴 불러오기"에 아래 코드를 붙여넣으세요.\n$code';
  await Clipboard.setData(ClipboardData(text: text));
  try {
    await SharePlus.instance.share(ShareParams(text: text, subject: 'FitRoutine 루틴 공유'));
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('공유 코드를 클립보드에 복사했어요.')));
    }
  }
}

/// 하루 계획 상세. 오늘 화면과 달력 상세에서 공용으로 쓴다.
/// 세트 체크, 횟수/무게 수정, 세트 추가, 운동 교체/삭제, 완료 처리.
class DayPlanView extends StatelessWidget {
  const DayPlanView({super.key, required this.plan, this.editable = true, bool? logging, this.top = const []})
      : logging = logging ?? editable;
  final DayPlan plan;

  /// 목록 맨 위에 붙여 같이 스크롤되는 위젯(오늘 화면의 이번 주 달력 등).
  final List<Widget> top;

  /// 운동 교체/제외/세트 추가/부위 바꾸기 허용.
  final bool editable;

  /// 세트 체크·실제 수행 입력·완료 허용 (오늘/과거만).
  final bool logging;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    if (plan.isRest) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.self_improvement, size: 72, color: cs.tertiary),
            const SizedBox(height: 12),
            Text('휴식일', style: text.headlineSmall),
            const SizedBox(height: 4),
            Text(plan.displayTitle, style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            const Text('잘 쉬는 것도 운동입니다. 스트레칭·수면·단백질.'),
          ],
        ),
      );
    }

    // 운동 목록이 스크롤 주체(ReorderableListView)여야 손잡이를 끌어 화면 끝에 대면 자동으로 스크롤된다.
    // 위·아래 내용은 header/footer 로 붙인다.
    final head = <Widget>[
        ...top,
        _Header(plan: plan),
        AwakenBanner(plan: plan),
        DeloadBanner(plan: plan),
        if (!plan.isFinished) AlcoholBanner(plan: plan),
        if (plan.skipped)
          Card(
            color: cs.tertiaryContainer,
            child: ListTile(
              leading: Icon(Icons.self_improvement, color: cs.onTertiaryContainer),
              title: Text('휴식한 날', style: TextStyle(color: cs.onTertiaryContainer, fontWeight: FontWeight.bold)),
              subtitle: Text(
                state.currentUser?.restMode == 'keep'
                    ? '계획한 루틴은 그대로 두고 이 날만 쉬었어요. 이후 루틴은 바뀌지 않아요.'
                    : '이 날을 쉬어서 이후 루틴을 뒤로 밀어 다시 맞췄어요.',
                style: TextStyle(color: cs.onTertiaryContainer),
              ),
              trailing: plan.isFinished || plan.date.isBefore(state.today)
                  ? null
                  : TextButton(onPressed: () => state.toggleRestDay(plan.date), child: const Text('운동하기')),
            ),
          ),
        if (plan.skipped && !plan.isFinished && plan.date.isBefore(state.today) && plan.exercises.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: FilledButton.icon(
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('이 날 운동했어요 (계획대로 완료로 표시)'),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('운동한 날로 되돌릴까요?'),
                    content: const Text('아래 루틴의 모든 세트를 계획대로 한 것으로 체크하고 완료 처리해요. '
                        "무게·횟수가 달랐다면 완료 후 '다시 열기'로 고칠 수 있어요."),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('운동했어요')),
                    ],
                  ),
                );
                if (ok == true) await state.markDoneAsPlanned(plan);
              },
            ),
          ),
        if (logging && !plan.isFinished && plan.exercises.isNotEmpty && !plan.exercises.any((e) => e.anyCompleted))
          ConditionCard(key: ValueKey('cond-${plan.id}-${plan.loadFactor}-${plan.estimatedMinutes}'), plan: plan),
        if (logging && !plan.isFinished && plan.exercises.isNotEmpty)
          _WorkoutClock(plan: plan, onStart: () => state.startWorkout(plan)),
        if (plan.partnerName != null && !plan.isFinished) _PartnerConditionLine(plan: plan),
        if (plan.partnerName != null) _PartnerStyleTile(plan: plan),
        const SizedBox(height: 8),
    ];
    // 오늘·앞으로 쉬기로 한 날은 운동 목록·추가·완료 버튼을 숨긴다('운동하기'로 되돌리면 다시 보임).
    final restNow = plan.skipped && !plan.isFinished && !plan.date.isBefore(state.today);
    final tail = <Widget>[
      if (!restNow) ...[
        if (editable && !plan.isFinished && plan.exercises.length > 1)
          Padding(
            padding: const EdgeInsets.only(left: 6, top: 2),
            child: Text('≡ 손잡이를 끌어 순서를 바꾸면 다음 루틴에도 그 순서가 반영돼요.', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        if (editable && !plan.isFinished)
          Wrap(children: [
            TextButton.icon(
              onPressed: () => addExerciseDialog(context, plan),
              icon: const Icon(Icons.add),
              label: Text(plan.partnerName != null ? '운동 추가 (나만 또는 같이)' : '운동 추가'),
            ),
            TextButton.icon(
              onPressed: () => WorkoutPhotoSheet.show(context, plan),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('기록 사진 읽기 (워치·러닝 앱)'),
            ),
          ]),
        if (plan.exercises.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '보유 기구로 할 수 있는 운동이 없습니다. 헬스장 탭에서 기구를 추가하세요.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 16),
        if (logging && !plan.isFinished && plan.exercises.isNotEmpty)
          FilledButton.icon(
            onPressed: () => _finish(context, state),
            icon: const Icon(Icons.flag),
            label: Text(themeStyleOf(context).finishButton((plan.completionRatio * 100).round())),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          ),
        if (plan.isFinished)
          Column(children: [
            if (themeStyleOf(context) == AppThemeStyle.cute)
              const Padding(padding: EdgeInsets.only(bottom: 4), child: Mascot(mood: MascotMood.cheer, size: 84)),
            if (themeStyleOf(context) == AppThemeStyle.marine)
              const Padding(padding: EdgeInsets.only(bottom: 4), child: MarineHero(size: 150)),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.check_circle, color: cs.primary),
              const SizedBox(width: 8),
              Text(themeStyleOf(context).finishedLine((plan.completionRatio * 100).round()), style: text.titleMedium),
            ]),
            if (plan.actualMinutes != null)
              Text('실제 ${plan.actualMinutes}분 / 계획 ${plan.estimatedMinutes}분${plan.extraSetsDone > 0 ? ' · 추가 세트 ${plan.extraSetsDone}개' : ''}',
                  style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            if (plan.rpe != null)
              Text('체감 강도 ${plan.rpe}/10 · ${rpeLabel(plan.rpe!)}',
                  style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
              FilledButton.tonalIcon(
                onPressed: () => shareWorkoutImage(context, plan, state.currentUser?.name ?? ''),
                icon: const Icon(Icons.image_outlined),
                label: const Text('완료 카드 이미지 공유'),
              ),
              if (logging)
                TextButton(
                  onPressed: () => state.reopenDay(plan),
                  child: const Text('다시 열기'),
                ),
            ]),
          ]),
      ],
    ];
    final active = [if (!restNow) for (final e in plan.exercises) if (!e.skipMine) e];
    final shown = [...active, if (!restNow) for (final e in plan.exercises) if (e.skipMine) e];
    final list = ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: head),
      footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: tail),
      buildDefaultDragHandles: false,
      itemCount: shown.length,
      onReorderItem: (o, n) {
        // '나만 빼기'한 운동은 맨 아래 따로 모아 보여주고 순서 변경에서 뺀다(파트너 루틴 순서는 그대로).
        if (o >= active.length) return;
        final list = [...active];
        final item = list.removeAt(o);
        list.insert(n.clamp(0, list.length), item);
        state.reorderActive(plan, list);
      },
      proxyDecorator: (child, i, anim) => Material(color: Colors.transparent, elevation: 6, child: child),
      itemBuilder: (c, i) {
        final pe = shown[i];
        final skippedStart = pe.skipMine && (i == 0 || !shown[i - 1].skipMine);
        final sectionStart = !pe.skipMine && (i == 0 || SessionGenerator.sectionOf(pe) != SessionGenerator.sectionOf(shown[i - 1]));
        return Column(
          key: ObjectKey(pe),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (skippedStart) const _SectionLabel('제외된 운동 (나만 빼기)'),
            if (sectionStart) _SectionLabel(SessionGenerator.sectionLabel(SessionGenerator.sectionOf(pe))),
            _ExerciseCard(plan: plan, pe: pe, index: i, editable: editable && !plan.isFinished, logging: logging && !plan.isFinished),
          ],
        );
      },
    );
    // 오른쪽 끝 손잡이(또는 왼쪽으로 빠르게 쓸기)로 '한눈에 보기'를 연다.
    final scaffold = Scaffold.maybeOf(context);
    if (scaffold == null || !scaffold.hasEndDrawer || plan.exercises.isEmpty) return list;
    return Stack(children: [
      GestureDetector(
        onHorizontalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -500) scaffold.openEndDrawer();
        },
        child: list,
      ),
      const Positioned(right: 0, top: 120, child: OverviewEdgeTab()),
    ]);
  }

  Future<void> _finish(BuildContext context, AppState state) async {
    final ratio = plan.completionRatio;
    if (ratio < 1.0 && state.awakeningOn(plan.date)) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('🔥 각성모드'),
          content: Text('${(ratio * 100).round()}%만 했어요. 각성모드에서는 모든 세트를 끝내야 완료할 수 있어요.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('계속 운동'))],
        ),
      );
      return;
    }
    if (ratio < 1.0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('아직 체크하지 않은 세트가 있어요'),
          content: Text('${(ratio * 100).round()}%만 완료했습니다. 지금 끝낼까요? 안 한 세트는 실패로 기록돼 다음 강도 조절에 반영됩니다.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('계속 운동')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('끝내기')),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!context.mounted) return;
    final rpe = await showRpePicker(context);
    if (!context.mounted) return;
    final msgs = await state.finishDay(plan, rpe: rpe);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('수고했어요! 다음 루틴 반영'),
        content: SizedBox(
          width: double.maxFinite,
          child: msgs.isEmpty
              ? const Text('수행한 세트가 없어 강도는 그대로 유지됩니다.')
              : ListView(
                  shrinkWrap: true,
                  children: msgs
                      .map((m) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text('• $m'),
                          ))
                      .toList(),
                ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.pop(c);
              shareWorkoutImage(context, plan, state.currentUser?.name ?? '');
            },
            icon: const Icon(Icons.image_outlined),
            label: const Text('완료 카드 공유'),
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: const Text('확인')),
        ],
      ),
    );
  }
}

/// 함께하는 사람별 (이름, 무게). 무게는 그 사람이 입력한 컨디션 배율을 곱한 값.
List<(String, double)> _memberWeights(BuildContext context, DayPlan plan, PlannedExercise pe) {
  final state = context.read<AppState>();
  final members = state.membersOf(plan);
  if (members.isEmpty || plan.memberWeights.isEmpty) {
    final w = plan.partnerWeights[pe.exerciseId];
    return w == null ? const [] : [(plan.partnerName ?? '', _partnerWeight(context, plan, pe, plan.partnerName ?? '', w))];
  }
  return [
    for (final m in members)
      if (plan.memberWeights[m.uid]?[pe.exerciseId] case final w?) (m.name, _partnerWeight(context, plan, pe, m.name, w)),
  ];
}

/// 무게에 그 사람이 입력한 컨디션 배율을 곱한 값(기구 단위로 반올림).
double _partnerWeight(BuildContext context, DayPlan plan, PlannedExercise pe, String name, double base) {
  final pc = context.read<AppState>().conditionOf(plan.date, name) ?? context.read<AppState>().partnerConditionOn(plan.date);
  if (pc == null || pc.load == 1.0) return base;
  final inc = exerciseById(pe.exerciseId)!.loadType.increment;
  return max(inc, LoadEstimator.roundTo(base * pc.load, inc));
}

/// 파트너 날: 사람마다의 운동 성향과 함께 할 때의 성향(접어 두고 눌러서 지도 보기).
class _PartnerStyleTile extends StatefulWidget {
  const _PartnerStyleTile({required this.plan});
  final DayPlan plan;

  /// 파트너 공개 프로필은 화면을 다시 그릴 때마다 받지 않게 잠깐 들고 있는다.
  static final Map<String, Future<PartnerProfile?>> _cache = {};

  @override
  State<_PartnerStyleTile> createState() => _PartnerStyleTileState();
}

class _PartnerStyleTileState extends State<_PartnerStyleTile> {
  late Future<List<PartnerProfile?>> _future;

  @override
  void initState() {
    super.initState();
    final members = context.read<AppState>().membersOf(widget.plan);
    _future = !CloudSync.instance.signedIn || members.isEmpty
        ? Future.value(const [])
        : Future.wait([
            for (final m in members) _PartnerStyleTile._cache.putIfAbsent(m.uid, () => CloudSync.instance.fetchPartner(m.uid).catchError((_) => null)),
          ]);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final state = context.read<AppState>();
    return FutureBuilder<List<PartnerProfile?>>(
      future: _future,
      builder: (c, snap) {
        final others = (snap.data ?? const []).whereType<PartnerProfile>().toList();
        if (others.isEmpty) return const SizedBox.shrink();
        final people = [('나', state.myStyle), for (final o in others) (o.name, o.style)];
        final together = TrainingStyle.combine(people.map((p) => p.$2).toList());
        return Card(
          margin: const EdgeInsets.fromLTRB(0, 0, 0, 6),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              dense: true,
              tilePadding: const EdgeInsets.symmetric(horizontal: 12),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              leading: Icon(Icons.explore_outlined, color: cs.secondary, size: 20),
              title: Text('운동 성향 · 함께: ${together.name}', style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
              subtitle: Text(people.map((p) => '${p.$1} ${p.$2.name}').join(' · '), style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              children: [StyleCard(people: people)],
            ),
          ),
        );
      },
    );
  }
}

/// 파트너가 그날 입력한 컨디션을 보여준다. 아직 없으면 안내.
class _PartnerConditionLine extends StatelessWidget {
  const _PartnerConditionLine({required this.plan});
  final DayPlan plan;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final state = context.watch<AppState>();
    final conds = state.partnerConditionsOn(plan.date);
    final members = state.membersOf(plan);
    final names = members.isEmpty ? [plan.partnerName ?? ''] : members.map((m) => m.name).toList();
    final parts = [
      for (final n in names)
        if (conds.where((c) => c.name == n).firstOrNull case final c?)
          '$n ${c.condition}/10(무게 ${(c.load * 100).round()}%)'
        else
          '$n 미입력',
    ];
    final msg = conds.isEmpty
        ? '${plan.partnerName} 님은 아직 이 날 컨디션을 입력하지 않았어요. 입력하면 여기와 아래 무게에 반영돼요.'
        : '컨디션 · ${parts.join(' · ')} — 아래 무게에 반영됨.';
    final link = members.length == 1
        ? state.partners.where((p) => p.uid == members.first.uid && !p.pending).firstOrNull
        : state.partners.where((p) => p.name == plan.partnerName && !p.pending).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.group, size: 16, color: cs.secondary),
          const SizedBox(width: 6),
          Expanded(child: Text(msg, style: text.bodySmall?.copyWith(color: cs.secondary))),
          if (link != null)
            IconButton(
              tooltip: '${link.display}와 채팅',
              icon: Icon(Icons.chat_bubble_outline, size: 18, color: cs.secondary),
              visualDensity: VisualDensity.compact,
              onPressed: () => PartnerChatScreen.open(context, link),
            ),
        ],
      ),
    );
  }
}

/// 오늘 갈 헬스장 바꾸기: 없는 기구의 운동은 비슷한 운동으로 대체된다.
Future<void> switchGymDialog(BuildContext context, DayPlan plan) async {
  final state = context.read<AppState>();
  final current = state.gymOf(plan);
  if (state.gyms.length < 2 && !plan.atOtherGym) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('헬스장이 하나뿐이에요. 헬스장 탭에서 다른 헬스장을 추가하면 날짜마다 고를 수 있어요.')));
    return;
  }
  final picked = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('이 날 갈 헬스장'),
      children: [
        for (final g in state.gyms)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, g.id),
            child: Row(children: [
              Icon(g.id == current?.id ? Icons.radio_button_checked : Icons.radio_button_off, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text('${g.name} · 기구 ${g.equipment.length}개')),
            ]),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 8, 24, 4),
          child: Text('없는 기구의 운동은 같은 부위의 비슷한 운동으로 바뀝니다. 세트·횟수 틀은 유지돼요.', style: TextStyle(fontSize: 12)),
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  // 아직 안 고른 날: 고른 헬스장으로 확정(다르면 그 기구로 같은 부위를 다시 짬).
  if (state.needsGymPick(plan)) {
    await state.pickDayGym(plan, picked);
    return;
  }
  final mode = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('루틴은 어떻게 할까요?'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, 'rebuild'),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.auto_awesome),
            title: Text('이 헬스장 기구로 새로 짜기'),
            subtitle: Text('같은 부위로, 그 헬스장에만 있는 머신까지 후보로 다시 구성'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, 'swap'),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.swap_horiz),
            title: Text('지금 루틴 유지, 없는 기구만 대체'),
            subtitle: Text('짜둔 운동은 그대로 두고 그 헬스장에 없는 기구의 운동만 비슷한 운동으로'),
          ),
        ),
      ],
    ),
  );
  if (mode == null || !context.mounted) return;
  if (mode == 'rebuild') {
    if (!await confirmRebuildIfStarted(context, plan)) return;
    await state.rebuildDayAtGym(plan, picked);
    if (context.mounted) {
      final name = state.gyms.firstWhere((g) => g.id == picked).name;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$name 기구로 같은 부위 루틴을 새로 짰어요.')));
    }
    return;
  }
  final msgs = await state.switchDayGym(plan, picked);
  if (!context.mounted) return;
  final gymName = state.gyms.firstWhere((g) => g.id == picked).name;
  if (msgs.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$gymName 기준으로 설정. 바꿀 운동이 없어요.')));
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('$gymName 기준으로 조정'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(shrinkWrap: true, children: [for (final m in msgs) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('• $m'))]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('확인'))],
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.plan});
  final DayPlan plan;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final state = context.watch<AppState>();
    final gym = state.gymOf(plan);
    return Card(
      color: cs.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(plan.displayTitle,
                      style: text.titleLarge?.copyWith(color: cs.onPrimaryContainer, fontWeight: FontWeight.bold)),
                ),
                if (!plan.isFinished && !state.awakeningOn(plan.date))
                  IconButton(
                    tooltip: '부위 바꾸기',
                    icon: Icon(Icons.swap_horiz, color: cs.onPrimaryContainer),
                    onPressed: () => changeDayFocusDialog(context, plan),
                  ),
                if (plan.exercises.isNotEmpty)
                  IconButton(
                    tooltip: '루틴 공유 (파트너와 같은 운동)',
                    icon: Icon(Icons.share, color: cs.onPrimaryContainer),
                    onPressed: () => shareRoutine(context, plan),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final g in plan.shownFocus)
                  Chip(label: Text(g.label), visualDensity: VisualDensity.compact),
                if (plan.atOtherGym || gym != null)
                  ActionChip(
                    avatar: Icon(Icons.place_outlined, size: 16, color: cs.primary),
                    label: Text(plan.atOtherGym
                        ? '${plan.venueName} (파트너 헬스장)'
                        : state.needsGymPick(plan)
                            ? '헬스장 미정 · 정하기'
                            : gym!.name),
                    visualDensity: VisualDensity.compact,
                    onPressed: plan.isFinished ? null : () => switchGymDialog(context, plan),
                  ),
                if (!plan.isFinished)
                  ActionChip(
                    avatar: Icon(Icons.local_bar, size: 16, color: cs.primary),
                    label: Text(state.drinksOn(plan.date).isEmpty ? '술 약속' : '술 약속 ${state.drinksOn(plan.date).length}'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showDrinkSheet(context, plan.date),
                  ),
                if (!plan.isFinished && !plan.isRest)
                  ActionChip(
                    avatar: Icon(Icons.tune, size: 16, color: cs.primary),
                    label: const Text('무게 다시 맞추기'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      final n = await state.rebalanceWeights(plan);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(n == 0 ? '이미 지금 기준에 맞는 무게예요.' : '운동 $n개 무게를 다시 맞췄어요. 운동·세트 수·순서는 그대로예요.'),
                      ));
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(children: [
              Icon(Icons.schedule, size: 16, color: cs.onPrimaryContainer),
              const SizedBox(width: 4),
              Text('예상 ${plan.estimatedMinutes}분 · ${plan.exercises.length}개 운동',
                  style: text.bodyMedium?.copyWith(color: cs.onPrimaryContainer)),
              if (plan.intensityFactor < 1.0) ...[
                const SizedBox(width: 10),
                Icon(Icons.battery_3_bar, size: 16, color: cs.onPrimaryContainer),
                Text(' 피로 누적 → 볼륨 ${(plan.intensityFactor * 100).round()}%',
                    style: text.bodySmall?.copyWith(color: cs.onPrimaryContainer)),
              ],
            ]),
            if (plan.condition != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Icon(Icons.monitor_heart_outlined, size: 16, color: cs.onPrimaryContainer),
                  const SizedBox(width: 4),
                  Text('컨디션 ${plan.condition}/10 · 무게 ${(plan.loadFactor * 100).round()}%',
                      style: text.bodyMedium?.copyWith(color: cs.onPrimaryContainer)),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

/// 운동 시작 버튼과 경과 시간. 시작 전엔 버튼, 시작 후엔 경과/예상 시간 표시(30초마다 갱신).
class _WorkoutClock extends StatefulWidget {
  const _WorkoutClock({required this.plan, required this.onStart});
  final DayPlan plan;
  final VoidCallback onStart;

  @override
  State<_WorkoutClock> createState() => _WorkoutClockState();
}

class _WorkoutClockState extends State<_WorkoutClock> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final p = widget.plan;
    if (!p.isStarted) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: widget.onStart,
              icon: const Icon(Icons.play_arrow),
              label: Text('운동 시작 (예상 ${p.estimatedMinutes}분)'),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), textStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.outlined(
            tooltip: '이미 시작했어요(시각 입력)',
            icon: const Icon(Icons.schedule),
            onPressed: () async {
              final t = await showTimePicker(context: context, initialTime: TimeOfDay.now());
              if (t == null || !context.mounted) return;
              final now = DateTime.now();
              var at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
              if (at.isAfter(now)) at = at.subtract(const Duration(days: 1));
              await context.read<AppState>().setWorkoutStart(p, at);
            },
          ),
        ]),
      );
    }
    final elapsed = p.actualMinutes ?? 0;
    final over = p.estimatedMinutes > 0 && elapsed > p.estimatedMinutes;
    final start = p.startedAt!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Icon(Icons.timer_outlined, size: 18, color: over ? cs.error : cs.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '경과 $elapsed분 / 예상 ${p.estimatedMinutes}분 · ${start.hour.toString().padLeft(2, '0')}:${start.minute.toString().padLeft(2, '0')} 시작'
            '${p.extraSetsDone > 0 ? ' · 추가 세트 ${p.extraSetsDone}' : ''}',
            style: text.bodyMedium?.copyWith(color: over ? cs.error : cs.onSurfaceVariant, fontWeight: FontWeight.w600),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: '시작 시각',
          icon: Icon(Icons.more_horiz, size: 18, color: cs.onSurfaceVariant),
          onSelected: (v) async {
            final st = context.read<AppState>();
            if (v == 'pick') {
              final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(p.startedAt ?? DateTime.now()));
              if (t == null) return;
              final now = DateTime.now();
              var at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
              if (at.isAfter(now)) at = at.subtract(const Duration(days: 1)); // 자정 넘겨 시작한 경우
              await st.setWorkoutStart(p, at);
              return;
            }
            if (v == 'cancel') {
              final done = p.exercises.fold<int>(0, (a, e) => a + e.sets.where((s) => s.completed).length);
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('운동 시작을 취소할까요?'),
                  content: Text(done == 0
                      ? '시작 전 상태로 돌아가요.'
                      : '체크한 세트 $done개도 안 한 걸로 되돌려요. 되돌릴 수 없어요.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('아니요')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('시작 취소')),
                  ],
                ),
              );
              if (ok == true) await st.cancelWorkoutStart(p, clearSets: true);
              return;
            }
            await st.cancelWorkoutStart(p, resetToNow: v == 'now');
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'pick', child: Text('시작 시각 직접 정하기')),
            const PopupMenuItem(value: 'cancel', child: Text('시작 취소')),
            const PopupMenuItem(value: 'now', child: Text('시작 시각을 지금으로')),
          ],
        ),
      ]),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
      child: Row(children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: cs.primary, fontWeight: FontWeight.bold)),
        const SizedBox(width: 8),
        Expanded(child: Divider(color: cs.outlineVariant)),
      ]),
    );
  }
}

/// 운동에 쓸 수 있는 기구가 여러 종류일 때 어떤 기구를 헬스장에 추가할지 고른다.
Future<EquipmentType?> _pickEquipmentType(BuildContext context, Exercise e) => showDialog<EquipmentType>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('${e.name} · 어떤 기구를 추가할까요?'),
        children: [
          for (final t in e.equipment)
            SimpleDialogOption(onPressed: () => Navigator.pop(c, t), child: Text(t.label)),
        ],
      ),
    );

/// 운동 추가: 보유 기구로 가능한 운동을 부위별로 검색해서 고른다.
Future<void> addExerciseDialog(BuildContext context, DayPlan plan) async {
  final state = context.read<AppState>();
  // 이 다이얼로그에서 '기구 추가'로 넣은 기구(운동 id → 기구 id). 다시 누르면 취소.
  final addedEquip = <String, String>{};
  final dayGym = plan.atOtherGym ? null : state.gymOf(plan);
  var query = '';
  MuscleGroup? group;
  String? kind; // 맨몸·프리·머신·케이블·유산소
  var personal = plan.partnerName != null;
  final picked = await showAppSheet<(Exercise, bool, EquipmentType?)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final available = state.availableFor(plan);
      // 검색어에 기구 이름(스미스 등)이 있으면 그 기구로.
      EquipmentType? named(Exercise e) {
        final t = equipmentNamedIn(e, query);
        return t != null && available.contains(t) ? t : null;
      }
      EquipmentType eqOf(Exercise e) => named(e) ?? (e.canDoWith(available) ? e.pickEquipment(available) : e.equipment.first);
      final list = exerciseCatalog
          .where((e) => group == null || e.group == group)
          .where((e) => kind == null || _equipKind(eqOf(e)) == kind)
          .where((e) => exerciseMatches(e, query))
          .toList()
        ..sort((a, b) {
          final ca = a.canDoWith(available) ? 0 : 1, cb = b.canDoWith(available) ? 0 : 1;
          return ca != cb ? ca - cb : b.priority - a.priority;
        });
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        maxChildSize: 0.95,
        builder: (c, ctrl) => Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '운동 이름·부위 검색 (예: 스미스 스쿼트)'),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: const Text('전체'), selected: group == null, onSelected: (_) => setState(() => group = null)),
              ),
              for (final g in MuscleGroup.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(g.label), selected: group == g, onSelected: (_) => setState(() => group = g)),
                ),
            ]),
          ),
          // 기구 종류: 맨몸 / 프리(바벨·덤벨·케틀벨…) / 머신 / 케이블 / 유산소
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              for (final k in [null, ..._equipKinds])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(k ?? '전체 기구'),
                    selected: kind == k,
                    visualDensity: VisualDensity.compact,
                    avatar: k == null ? null : Icon(_equipKindIcon(k), size: 16),
                    onSelected: (_) => setState(() => kind = k),
                  ),
                ),
            ]),
          ),
          if (plan.partnerName != null)
            SwitchListTile(
              dense: true,
              value: personal,
              title: const Text('나만 하는 운동'),
              subtitle: Text(personal ? '${plan.partnerName}에게 보내지 않고 내 루틴에만 추가' : '${plan.partnerName}의 루틴에도 같이 추가'),
              onChanged: (v) => setState(() => personal = v),
            ),
          Expanded(
            child: ListView.builder(
              controller: ctrl,
              itemCount: list.length,
              itemBuilder: (c, i) {
                final e = list[i];
                final can = e.canDoWith(available);
                final added = addedEquip.containsKey(e.id);
                Widget? trailing = e.compound ? const Icon(Icons.fitness_center, size: 16) : null;
                if ((!can || added) && dayGym != null) {
                  trailing = added
                      ? FilledButton.tonalIcon(
                          onPressed: () async {
                            await state.removeEquipment(dayGym.id, addedEquip.remove(e.id)!);
                            setState(() {});
                          },
                          icon: const Icon(Icons.undo, size: 16),
                          label: const Text('추가 취소'),
                          style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                        )
                      : OutlinedButton.icon(
                          onPressed: () async {
                            final type = e.equipment.length == 1 ? e.equipment.first : await _pickEquipmentType(c, e);
                            if (type == null) return;
                            final id = await state.addEquipmentReturningId(dayGym.id, type);
                            if (id != null) setState(() => addedEquip[e.id] = id);
                          },
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('기구 추가'),
                          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                        );
                }
                return ListTile(
                  dense: true,
                  enabled: can,
                  leading: Opacity(opacity: can ? 1 : 0.45, child: ExerciseThumb(exerciseId: e.id, type: eqOf(e), size: 44)),
                  title: Text(e.name, style: can ? null : TextStyle(color: Theme.of(c).colorScheme.onSurfaceVariant)),
                  subtitle: Text(
                    '${named(e) != null ? '${named(e)!.label}로 · ' : ''}${e.group.label} · ${e.emphasis.take(2).join(' · ')}${can ? (added ? ' · ${dayGym?.name ?? ''}에 기구 추가됨' : '') : ' · 보유 기구 없음'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: trailing,
                  onTap: can ? () => Navigator.pop(c, (e, personal, named(e))) : null,
                );
              },
            ),
          ),
        ]),
      );
    }),
  );
  if (picked == null || !context.mounted) return;
  await state.addExercise(plan, picked.$1, personal: picked.$2, equipment: picked.$3);
}

class _ExerciseCard extends StatelessWidget {
  const _ExerciseCard({required this.plan, required this.pe, required this.index, required this.editable, required this.logging});
  final DayPlan plan;
  final PlannedExercise pe;
  final int index;
  final bool editable;
  final bool logging;

  @override
  Widget build(BuildContext context) {
    final ex = exerciseById(pe.exerciseId);
    if (ex == null) return const SizedBox.shrink();
    final state = context.read<AppState>();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isCardio = ex.loadType == LoadType.cardio;
    final isBw = ex.loadType == LoadType.bodyweight;
    final unit = isCardio ? '분' : (ex.id == 'plank' ? '초' : '회');
    final myEq = state.equipmentFor(plan, pe.equipmentType, pe: pe);
    final machines = state.machineChoices(plan, pe);
    // 손잡이(일자 바·로프·V 바 등)만 다른 같은 동작. 시작 전에만 바꿀 수 있다.
    final avail = state.availableFor(plan);
    final grips = editable && !pe.anyCompleted && !plan.isFinished && !pe.warmup
        ? [
            for (final id in gripVariants(pe.exerciseId))
              if (exerciseById(id) case final g? when g.canDoWith(avail) && gripFor(id, pe.equipmentType) != null) id,
          ]
        : const <String>[];
    // 시작 전엔 할 수 있는 기구를 종류와 상관없이 한 목록으로, 끝난 뒤엔 같은 종류 안에서만.
    final open = editable && !pe.anyCompleted && !plan.isFinished && !isCardio;
    final gear = open ? state.gearChoices(plan, pe) : [for (final m in machines) (pe.equipmentType, m)];
    final tools = open ? state.toolChoices(plan, pe) : const <EquipmentType>[];
    final baseGrip = gripFor(pe.exerciseId, pe.equipmentType);
    final handles = open && baseGrip != null ? (gripOptions[pe.exerciseId] ?? const <String>[]) : const <String>[];
    final frogs = grips.isEmpty ? const <(String, String)>[] : [for (final f in frogGripsFor(pe.exerciseId)) if (exerciseById(f.$2)?.canDoWith(avail) ?? false) f];
    final pickable = gear.length + tools.length >= 2 || grips.length >= 2 || handles.length >= 2;
    // 슈퍼세트: 묶음 표시(A1·A2)와 테두리, 앞뒤 카드 간격 좁히기.
    final group = state.supersetOf(plan, pe);
    final inSs = group.length > 1;
    final ssNext = state.supersetNextCandidate(plan, pe);
    final canLink = editable && !plan.isFinished && ssNext != null && (pe.superset == null || ssNext.superset != pe.superset);
    String? ssLabel;
    if (inSs) {
      final ids = <String>[];
      for (final e in plan.exercises) {
        if (e.superset != null && !ids.contains(e.superset)) ids.add(e.superset!);
      }
      final letter = String.fromCharCode(65 + ids.indexOf(pe.superset!).clamp(0, 25));
      ssLabel = '$letter${group.indexOf(pe) + 1}';
    }
    final baseShape = Theme.of(context).cardTheme.shape;
    final ssShape = inSs && baseShape is RoundedRectangleBorder ? baseShape.copyWith(side: BorderSide(color: cs.primary, width: 1.5)) : null;

    return Card(
      margin: EdgeInsets.only(top: inSs && group.first != pe ? 2 : 6, bottom: inSs && group.last != pe ? 2 : 6),
      shape: ssShape ?? (inSs ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: cs.primary, width: 1.5)) : null),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ssLabel != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  group.last == pe ? '🔗 슈퍼세트 $ssLabel · 끝나면 휴식 ${pe.restSeconds}초' : '🔗 슈퍼세트 $ssLabel · 쉬지 않고 다음 운동으로',
                  style: text.labelMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w700),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => ExerciseSheet.show(context, ex, pe.equipmentType),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10, top: 2),
                    child: myEq != null && myEq.hasPhoto
                        ? EquipmentThumb(eq: myEq, size: 48)
                        : ExerciseThumb(exerciseId: ex.id, type: pe.equipmentType, size: 48),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => ExerciseSheet.show(context, ex, pe.equipmentType),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Flexible(
                            child: Text(
                              ex.name,
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                decoration: pe.skipMine ? TextDecoration.lineThrough : null,
                                color: pe.skipMine ? cs.onSurfaceVariant : null,
                              ),
                            ),
                          ),
                          if (pe.pinned) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.push_pin, size: 16, color: cs.primary)),
                        ]),
                        if (pe.skipMine)
                          Text('나는 이번엔 빼요 · ${plan.partnerName}는 그대로', style: text.bodySmall?.copyWith(color: cs.secondary)),
                        InkWell(
                          // 같은 종류 기구가 여러 대면 눌러서 실제로 쓴 기구를 고른다(기구마다 무게를 따로 기억).
                          onTap: pickable ? () => _pickMachine(context, state, gear, grips, tools, frogs, handles) : null,
                          child: Row(children: [
                            Icon(isBw ? Icons.accessibility_new : Icons.fitness_center, size: 14, color: cs.primary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                [state.equipmentLabelFor(plan, pe.equipmentType, pe: pe), if (baseGrip != null) pe.grip ?? baseGrip].join(' · '),
                                style: text.bodyMedium?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (pickable) Icon(Icons.arrow_drop_down, size: 18, color: cs.primary),
                          ]),
                        ),
                        Text('${pe.effectiveGroup.label}${pe.groupOverride != null ? '(타깃 변경)' : ''}${pe.restSeconds > 0 ? ' · 휴식 ${pe.restSeconds}초' : ''}${myEq != null && myEq.displayName != pe.equipmentType.label ? ' · ${pe.equipmentType.label}' : ''}',
                            style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                        if (!isCardio && !isBw && myEq != null && myEq.sledMatters && pe.sets.isNotEmpty)
                          Builder(builder: (_) {
                            final shown = pe.topSet.effectiveWeight * state.weightFactor(plan, pe.equipmentType, pe: pe);
                            // 한쪽 기준 기구이거나, 합계 기준 기구를 한쪽씩 하는 경우 → 빈 기구 무게도 한쪽 몫(반).
                            final perSide = myEq.effectiveBasis == 'perSide' || pe.oneSide;
                            final side = perSide ? '한쪽 ' : '';
                            final empty = myEq.emptyKg == null ? null : (perSide ? myEq.emptyKg! / 2 : myEq.emptyKg!);
                            final String line;
                            if (empty == null) {
                              line = '$side원판 기준 · 빈 기구 무게는 기구 수정에서';
                            } else if (myEq.effectivePlateBasis == 'full') {
                              line = '$side기구 포함 ${_fmt(shown)}kg = 원판 ${_fmt(max(0, shown - empty))}kg + 빈 기구 ${_fmt(empty)}kg';
                            } else {
                              line = '$side원판 ${_fmt(shown)}kg + 빈 기구 ${_fmt(empty)}kg = 기구 포함 ${_fmt(shown + empty)}kg';
                            }
                            return Text(line, style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant));
                          }),
                        if (pe.note != null && pe.note!.isNotEmpty)
                          Text(
                              plan.isFinished || pe.anyCompleted || plan.date.isBefore(state.today)
                                  ? pe.note!
                                  : AppState.liveNote(pe.note!, state.progress[pe.exerciseId], plan.date),
                              style: text.bodySmall?.copyWith(color: pe.personal ? cs.secondary : cs.tertiary)),
                        if (pe.fatiguePct > 0)
                          Text('앞 운동 피로 반영 · 무게 −${pe.fatiguePct}%', style: text.bodySmall?.copyWith(color: cs.tertiary)),
                        if (pe.gearPct > 0)
                          Text(_gearLine(state, pe), style: text.bodySmall?.copyWith(color: cs.tertiary)),
                        if (plan.partnerName != null && !isCardio && _memberWeights(context, plan, pe).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Icon(plan.members.length > 1 ? Icons.groups : Icons.group, size: 14, color: cs.secondary),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  isBw
                                      ? '${plan.partnerName}: 같은 횟수'
                                      : _memberWeights(context, plan, pe).map((w) => '${w.$1} ${_fmt(w.$2)}kg').join(' · '),
                                  style: text.bodySmall?.copyWith(color: cs.secondary, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ]),
                          ),
                      ],
                    ),
                  ),
                ),
                if (editable && !pe.skipMine)
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                      child: Icon(Icons.drag_handle, color: cs.onSurfaceVariant),
                    ),
                  ),
                if (editable)
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      switch (v) {
                        case 'swap':
                          await _swap(context, state, ex);
                        case 'add':
                          await state.addSet(plan, pe);
                        case 'removeSet':
                          await state.removeSet(plan, pe);
                        case 'remove':
                          if (plan.partnerName != null && !pe.personal) {
                            final both = await showDialog<String>(
                              context: context,
                              builder: (c) => SimpleDialog(
                                title: Text('${ex.name} 빼기'),
                                children: [
                                  SimpleDialogOption(
                                    onPressed: () => Navigator.pop(c, 'both'),
                                    child: Text('${plan.partnerName}도 같이 빼기'),
                                  ),
                                  SimpleDialogOption(
                                    onPressed: () => Navigator.pop(c, 'me'),
                                    child: Text('나만 빼기 (${plan.partnerName}는 그대로)'),
                                  ),
                                ],
                              ),
                            );
                            if (both == 'both') await state.removeExercise(plan, pe);
                            if (both == 'me') await state.toggleSkipMine(plan, pe);
                          } else {
                            await state.removeExercise(plan, pe);
                          }
                        case 'unskip':
                          await state.toggleSkipMine(plan, pe);
                        case 'pin':
                          await state.togglePin(plan, pe);
                        case 'oneSide':
                          await state.toggleOneSide(plan, pe);
                        case 'photo':
                          await WorkoutPhotoSheet.show(context, plan, target: pe);
                        case 'clearCardio':
                          await state.recordCardio(plan, ex, 0, CardioStats(), target: pe);
                        case 'dropAdd':
                          await state.addDropSet(plan, pe);
                        case 'dropRemove':
                          await state.removeDropSets(plan, pe);
                        case 'makeMain':
                          await state.makeMain(plan, pe);
                        case 'ssLink':
                          await state.linkSuperset(plan, pe);
                        case 'ssUnlink':
                          await state.unlinkSuperset(plan, pe);
                        case 'up':
                          await state.moveExercise(plan, pe, -1);
                        case 'down':
                          await state.moveExercise(plan, pe, 1);
                        default:
                          if (v.startsWith('type:')) {
                            await state.setEquipmentType(plan, pe, EquipmentType.values.byName(v.substring(5)));
                          } else if (v.startsWith('side:')) {
                            final to = exerciseById(v.substring(5));
                            if (to != null) await _applySwap(context, state, ex, to);
                          } else if (v.startsWith('target:')) {
                            final g = v.substring(7);
                            await state.setExerciseTarget(plan, pe, g == ex.group.name ? null : MuscleGroup.parse(g));
                          }
                      }
                    },
                    itemBuilder: (_) => [
                      if (ex.altGroups.isNotEmpty)
                        for (final g in [ex.group, ...ex.altGroups])
                          PopupMenuItem(
                            value: 'target:${g.name}',
                            child: Text('${pe.effectiveGroup == g ? '✓ ' : ''}타깃: ${g.label}'),
                          ),
                      PopupMenuItem(value: 'pin', child: Text(pe.pinned ? '📌 고정 해제' : '📌 고정 (다시 짜도 유지)')),
                      // 원래 한쪽씩 하는 운동(원암 랫풀다운 등)은 '한쪽씩 하기' 대신 양쪽 운동으로 바꾸기.
                      // 양쪽 운동에 전용 한쪽 버전이 있으면 그 운동으로 바꾸기, 없으면 좌우 각각 표시만 켜기.
                      if (!isCardio && !ex.activity) ...[
                        if (pe.oneSide)
                          const PopupMenuItem(value: 'oneSide', child: Text('양쪽 같이 하기'))
                        else if (ex.unilateral) ...[
                          if (bothSidesOf(ex.id) case final b? when b.canDoWith(state.availableFor(plan)))
                            PopupMenuItem(value: 'side:${b.id}', child: Text('양쪽으로 바꾸기 (${b.name})')),
                        ] else if (oneSideOf(ex.id) case final o? when o.canDoWith(state.availableFor(plan)))
                          PopupMenuItem(value: 'side:${o.id}', child: Text('한쪽씩 하기 (${o.name}으로 바꾸기)'))
                        else if (canDoOneSide(ex))
                          const PopupMenuItem(value: 'oneSide', child: Text('한쪽씩 하기 (원레그·원암, 좌우 각각)')),
                      ],
                      // 같은 동작을 다른 도구로(고블릿: 케틀벨 ↔ 덤벨).
                      if (!isCardio && !pe.anyCompleted && !plan.isFinished)
                        for (final t in ex.equipment)
                          if (t != pe.equipmentType && ex.equipment.length >= 2)
                            PopupMenuItem(value: 'type:${t.name}', child: Text('${_ro(t.label)} 바꾸기')),
                      if (pe.skipMine) const PopupMenuItem(value: 'unskip', child: Text('나도 다시 하기')),
                      if (isCardio) const PopupMenuItem(value: 'photo', child: Text('📷 기록 사진으로 채우기')),
                      if (isCardio && pe.cardio != null && !pe.cardio!.isEmpty) const PopupMenuItem(value: 'clearCardio', child: Text('세부 기록 지우기')),
                      if ((editable || logging) && !plan.isFinished && !pe.skipMine && !pe.warmup && !isCardio && !isBw)
                        PopupMenuItem(value: 'dropAdd', child: Text(pe.drops == 0 ? '⬇ 마지막 세트에 드랍세트 추가' : '⬇ 드랍 한 단계 더')),
                      if ((editable || logging) && !plan.isFinished && pe.drops > 0)
                        const PopupMenuItem(value: 'dropRemove', child: Text('드랍세트 빼기')),
                      if (pe.warmup && editable && !plan.isFinished && !isCardio && !stretchIds.contains(pe.exerciseId))
                        const PopupMenuItem(value: 'makeMain', child: Text('워밍업 끄기 (본 운동으로)')),
                      if (canLink)
                        PopupMenuItem(value: 'ssLink', child: Text('🔗 다음 운동과 슈퍼세트로 묶기 (${exerciseById(ssNext.exerciseId)?.name ?? ''})')),
                      if (inSs && editable && !plan.isFinished) const PopupMenuItem(value: 'ssUnlink', child: Text('슈퍼세트에서 빼기')),
                      const PopupMenuItem(value: 'up', child: Text('↑ 위로')),
                      const PopupMenuItem(value: 'down', child: Text('↓ 아래로')),
                      PopupMenuItem(value: 'swap', child: Text('다른 운동으로 교체')),
                      PopupMenuItem(value: 'remove', child: Text('이 운동 제외')),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < pe.sets.length; i++) ...[
              _SetRow(
                index: i,
                set: pe.sets[i],
                drop: pe.isDrop(i),
                unit: unit,
                showWeight: !isCardio && !isBw,
                levelText: isCardio && pe.sets[i].effectiveLevel != null && cardioLevels[ex.id] != null
                    ? cardioLevels[ex.id]!.format(pe.sets[i].effectiveLevel!, s: pe.sets[i].effectiveSpeed)
                    : null,
                // 나만 뺀 운동은 체크·수정 잠금.
                editable: logging && !pe.skipMine,
                planning: editable && !logging && !pe.skipMine,
                weightFactor: state.weightFactor(plan, pe.equipmentType, pe: pe),
                weightSuffix: state.weightBasisLabel(plan, pe.equipmentType, pe: pe),
                eachSide: pe.oneSide,
                onToggle: () async {
                  await state.toggleSet(plan, pe, i);
                  // 파트너와 함께하는 날은 서로 번갈아 하니 휴식 타이머를 띄우지 않는다.
                  if (!pe.sets[i].completed || !context.mounted) return;
                  // 슈퍼세트: 다음 운동의 같은 세트가 남았으면 쉬지 않고 바로 넘어간다.
                  final k = group.indexOf(pe);
                  final after = inSs && k < group.length - 1 ? group[k + 1] : null;
                  // 다음이 드랍세트면 쉬지 않고 바로 무게만 내려 이어서.
                  if (pe.isDrop(i + 1) && !pe.sets[i + 1].completed) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      duration: Duration(seconds: 2),
                      content: Text('⬇ 쉬지 말고 무게만 내려서 바로 드랍세트'),
                    ));
                    return;
                  }
                  if (after != null && i < after.sets.length && !after.sets[i].completed) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      duration: const Duration(seconds: 2),
                      content: Text('🔗 바로 ${exerciseById(after.exerciseId)?.name ?? '다음 운동'} ${i + 1}세트'),
                    ));
                    return;
                  }
                  // 묶음 마지막 운동이면 묶음 중 가장 세트가 많은 운동 기준으로 다음 라운드가 남았는지 본다.
                  final rounds = inSs ? group.map((e) => e.sets.length).reduce(max) : pe.sets.length;
                  // 파트너와 함께하는 날은 서로 번갈아 하니 휴식 타이머를 띄우지 않는다.
                  if (plan.partnerName == null && pe.restSeconds > 0 && i < rounds - 1) {
                    RestTimerSheet.show(context, pe.restSeconds);
                  }
                },
                onEdit: () => _editSet(context, state, i, unit, !isCardio && !isBw, planning: editable && !logging),
              ),
              // 방금 끝낸 세트(다음 세트는 아직) 아래에 다음 세트 추천.
              if (logging && !pe.skipMine && !pe.warmup && pe.sets[i].completed && i + 1 < pe.sets.length && !pe.sets[i + 1].completed && !pe.isDrop(i + 1))
                if (adviseNextSet(ex, pe.sets[i], pe.sets[i + 1],
                    step: state.stepForPlan(plan)[pe.equipmentType] ?? ex.loadType.increment,
                    factor: state.weightFactor(plan, pe.equipmentType, pe: pe),
                    unit: unit) case final adv?)
                  _AdviceLine(advice: adv, onApply: () => state.applyToRemainingSets(plan, pe, i + 1, weight: adv.weight, reps: adv.reps)),
            ],
            if (isCardio && pe.cardio != null && !pe.cardio!.isEmpty) _CardioStatsLine(stats: pe.cardio!),
            if ((editable || logging) && !pe.skipMine)
              Row(children: [
                TextButton.icon(
                  onPressed: pe.sets.length > 1 ? () => state.removeSet(plan, pe) : null,
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                  label: Text(isCardio ? '구간 빼기' : '세트 빼기'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
                TextButton.icon(
                  onPressed: () => state.addSet(plan, pe),
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                  label: Text(isCardio ? '구간 추가 (레벨 바꿔 기록)' : '세트 추가'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
              ]),
          ],
        ),
      ),
    );
  }

  Future<void> _editSet(BuildContext context, AppState state, int i, String unit, bool showWeight, {bool planning = false}) async {
    final s = pe.sets[i];
    final ex = exerciseById(pe.exerciseId);
    final spec = ex == null ? null : cardioLevels[ex.id];
    final f = state.weightFactor(plan, pe.equipmentType, pe: pe);
    final basis = state.weightBasisLabel(plan, pe.equipmentType, pe: pe);
    // 한 칸은 화면 기준(한쪽 기준 기구면 한쪽 무게)
    final step = (state.stepForPlan(plan)[pe.equipmentType] ?? ex?.loadType.increment ?? 2.5) * f;
    final isCardio = ex?.loadType == LoadType.cardio;
    final result = await SetEditorSheet.show(
      context,
      title: planning
          ? '${ex?.name ?? ''} ${i + 1}세트 처방 바꾸기${basis.isEmpty ? '' : ' · $basis'}'
          : '${ex?.name ?? ''} ${i + 1}세트 실제 수행${basis.isEmpty ? '' : ' · $basis'}',
      targetReps: s.targetReps,
      targetWeight: s.targetWeight * f,
      initialReps: planning ? s.targetReps : s.effectiveReps,
      initialWeight: (planning ? s.targetWeight : s.effectiveWeight) * f,
      weightStep: step,
      unit: unit,
      showWeight: showWeight,
      levelSpec: spec,
      initialLevel: planning ? s.level : s.effectiveLevel,
      initialSpeed: (planning ? s.speed : s.effectiveSpeed) ??
          (ex == null || state.currentUser == null ? null : SessionGenerator.cardioSpeedFor(ex, state.currentUser!, state.progress[ex.id])),
      maxReps: isCardio ? 1440 : 999, // 횟수는 사실상 제한 없음(유산소는 분, 24시간)
      onlyThis: planning && pe.sets.length > 1 ? (state.currentUser?.oneSetEdit ?? false) : null,
    );
    if (result == null) return;
    final weight = showWeight ? result.$2 / f : null;
    if (planning) {
      final only = pe.sets.length > 1 && SetEditorSheet.lastOnlyThis;
      if (pe.sets.length > 1 && only != (state.currentUser?.oneSetEdit ?? false)) {
        await state.updateProfile((u) => u.oneSetEdit = only);
      }
      await state.setTarget(plan, pe, index: i, reps: result.$1, weight: weight, level: result.$3, speed: result.$4, onlyThis: only);
    } else {
      await state.updateSet(plan, pe, i, reps: result.$1, weight: weight, level: result.$3, speed: result.$4); // 완료 체크는 체크박스로만
    }
  }

  /// '덤벨로', '바벨로', '머신으로': 받침 없거나 ㄹ이면 '로'.
  static String _ro(String w) {
    final name = w.split('(').first.trim();
    if (name.isEmpty) return w;
    final c = name.codeUnitAt(name.length - 1);
    if (c < 0xAC00 || c > 0xD7A3) return '$name(으)로';
    final jong = (c - 0xAC00) % 28;
    return jong == 0 || jong == 8 ? '$name로' : '$name으로';
  }

  /// 같은 종류 기구가 여러 대일 때 실제로 쓰는(쓴) 기구 고르기.
  Future<void> _pickMachine(BuildContext context, AppState state, List<(EquipmentType, String)> gear, List<String> grips, List<EquipmentType> tools,
      List<(String, String)> frogs, List<String> handles) async {
    final current = state.equipmentLabelFor(plan, pe.equipmentType, pe: pe);
    final prog = state.progress[pe.exerciseId];
    final f = state.weightFactor(plan, pe.equipmentType, pe: pe);
    final done = pe.anyCompleted || plan.isFinished;
    final showGear = gear.length + tools.length >= 2;
    final baseGrip = gripFor(pe.exerciseId, pe.equipmentType);
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(done ? '실제로 한 기구' : !showGear ? '어느 손잡이로 할까요?' : '어느 기구로 할까요?'),
        children: [
          if (showGear) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                done ? '기록을 고른 기구로 옮겨요.' : '머신·케이블은 기구마다 무게를 따로 기억해요. 바벨·덤벨은 하나로 봐요.',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            for (var k = 0; k < gear.length; k++)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, 'gear:$k'),
                child: Row(children: [
                  Icon(gear[k].$1 == pe.equipmentType && gear[k].$2 == current ? Icons.radio_button_checked : Icons.radio_button_off, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(gear[k].$2)),
                  if (gear[k].$1 == pe.equipmentType && pe.equipmentType.perMachine)
                    if (prog?.machineWeights[gear[k].$2] case final w?) Text('${_fmt(w * f)}kg', style: Theme.of(c).textTheme.bodySmall),
                ]),
              ),
            for (final t in tools)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, 'type:${t.name}'),
                child: Row(children: [
                  Icon(t == pe.equipmentType ? Icons.radio_button_checked : Icons.radio_button_off, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t.label)),
                ]),
              ),
          ],
          if (handles.length >= 2) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(24, showGear ? 12 : 0, 24, 4),
              child: const Text('손잡이 — 다음에도 그 손잡이로 나와요. 무게는 그대로예요.', style: TextStyle(fontSize: 12)),
            ),
            for (final h in handles)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, 'handle:$h'),
                child: Row(children: [
                  Icon((pe.grip ?? baseGrip) == h ? Icons.radio_button_checked : Icons.radio_button_off, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(h)),
                ]),
              ),
          ],
          if (grips.length >= 2) ...[
            Padding(
              padding: EdgeInsets.fromLTRB(24, showGear ? 12 : 0, 24, 4),
              child: const Text('손잡이(바) — 바꾸면 그 손잡이 기록으로 무게를 다시 잡아요.', style: TextStyle(fontSize: 12)),
            ),
            for (final id in grips)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, 'grip:$id'),
                child: Row(children: [
                  Icon(id == pe.exerciseId && pe.grip == null ? Icons.radio_button_checked : Icons.radio_button_off, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text('${gripFor(id, pe.equipmentType)} · ${exerciseById(id)!.name}')),
                ]),
              ),
            for (var k = 0; k < frogs.length; k++)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, 'frog:$k'),
                child: Row(children: [
                  Icon(pe.grip == frogs[k].$1 ? Icons.radio_button_checked : Icons.radio_button_off, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(frogs[k].$1)),
                ]),
              ),
          ],
        ],
      ),
    );
    if (picked == null) return;
    if (picked.startsWith('type:')) {
      final t = EquipmentType.values.byName(picked.substring(5));
      await state.setEquipmentType(plan, pe, t);
      return;
    }
    if (picked.startsWith('grip:')) {
      final id = picked.substring(5);
      if (id != pe.exerciseId || pe.grip != null) await state.setGrip(plan, pe, id, null);
      return;
    }
    if (picked.startsWith('frog:')) {
      final f = frogs[int.parse(picked.substring(5))];
      if (f.$1 != pe.grip || f.$2 != pe.exerciseId) await state.setGrip(plan, pe, f.$2, f.$1);
      return;
    }
    if (picked.startsWith('handle:')) {
      final h = picked.substring(7);
      await state.setGrip(plan, pe, pe.exerciseId, h == baseGrip ? null : h);
      return;
    }
    final g = gear[int.parse(picked.substring(5))];
    final others = await state.pickGear(plan, pe, g.$1, g.$2);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('앞으로 ${exerciseById(pe.exerciseId)?.name ?? '이 운동'}은(는) ${g.$2}(으)로 짜요${others > 0 ? ' · 다른 $others일도 바꿨어요' : ''}.'),
      ));
    }
  }

  Future<void> _swap(BuildContext context, AppState state, Exercise ex) async {
    final available = state.availableFor(plan);
    final List<Exercise> options;
    if (pe.warmup) {
      // 워밍업 칸: 부위에 상관없이 워밍업 전용 + 가볍게 할 수 있는 운동 전부.
      // 오늘 부위의 활성화 운동 → 다른 워밍업 전용 → 나머지 순.
      final todayGroups = {for (final e in plan.exercises) if (!e.warmup) e.effectiveGroup};
      int rank(Exercise e) => e.warmupOnly
          ? 0
          : (todayGroups.contains(e.group) || e.altGroups.any(todayGroups.contains))
              ? 1
              : 2;
      options = exerciseCatalog
          .where((e) => e.id != ex.id && !e.activity && e.canDoWith(available))
          .toList()
        ..sort((a, b) => rank(a).compareTo(rank(b)));
    } else {
      // 처음엔 같은 부위(보조로 쓰는 운동 포함)만 보이고, 부위 칩으로 다른 부위로도 바꿀 수 있다.
      // 각성모드에서는 같은 부위 안에서만.
      final sameOnly = state.awakeningOn(plan.date);
      options = exerciseCatalog
          .where((e) =>
              e.id != ex.id &&
              (!sameOnly || e.group == ex.group || e.altGroups.contains(ex.group)) &&
              !e.warmupOnly &&
              (ex.activity || !e.activity) &&
              e.canDoWith(available))
          .toList();
    }
    final picks = ex.activity || pe.warmup
        ? const <SwapPick>[]
        : recommendSwaps(plan.exercises, plan.exercises.indexOf(pe), available, recent: state.recentExerciseIds(plan.date));
    // 필터: 기구 종류(맨몸·프리·머신·케이블·유산소) · 부위(워밍업 칸만) · 검색.
    String? kind;
    MuscleGroup? group = pe.warmup ? null : ex.group;
    var query = '';
    final chosen = await showAppSheet<Exercise>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, setSheet) {
        final cs = Theme.of(c).colorScheme;
        final q = query.trim().toLowerCase();
        bool pass(Exercise e) =>
            (kind == null || _equipKind(e.pickEquipment(available)) == kind) &&
            (group == null || e.group == group || e.altGroups.contains(group)) &&
            (q.isEmpty || e.name.toLowerCase().contains(q) || e.emphasis.any((x) => x.toLowerCase().contains(q)));
        final shown = options.where(pass).toList();
        final kinds = {for (final e in options) _equipKind(e.pickEquipment(available))};
        final groups = {for (final e in options) e.group};
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          builder: (c, ctrl) => ListView(
            controller: ctrl,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Text(pe.warmup ? '워밍업 교체 (가볍게 처방돼요)' : '${group?.label ?? '전체 부위'} 운동으로 교체', style: Theme.of(c).textTheme.titleMedium),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  decoration: InputDecoration(
                    hintText: '운동 이름 검색',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setSheet(() => query = '')),
                  ),
                  onChanged: (v) => setSheet(() => query = v),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final k in [null, ..._equipKinds.where(kinds.contains)])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: Text(k ?? '전체 기구'),
                        selected: kind == k,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setSheet(() => kind = k),
                      ),
                    ),
                ]),
              ),
              if (groups.length > 1)
                SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                    for (final g in [null, ...MuscleGroup.values.where(groups.contains)])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceChip(
                          label: Text(g?.label ?? '전체 부위'),
                          selected: group == g,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setSheet(() => group = g),
                        ),
                      ),
                  ]),
                ),
              if (picks.isNotEmpty && kind == null && (group == null || (!pe.warmup && group == ex.group)) && q.isEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text('추천 · 앞뒤 운동을 보고 골랐어요', style: Theme.of(c).textTheme.labelLarge?.copyWith(color: cs.primary)),
                ),
                for (final p in picks)
                  ListTile(
                    leading: Stack(clipBehavior: Clip.none, children: [
                      ExerciseThumb(exerciseId: p.exercise.id, type: p.exercise.pickEquipment(available), size: 44),
                      Positioned(right: -4, top: -4, child: Icon(Icons.auto_awesome, size: 16, color: cs.primary)),
                    ]),
                    title: Text(p.exercise.name),
                    subtitle: Text(p.reasons.isEmpty ? p.exercise.emphasis.join(' · ') : p.reasons.join(' · ')),
                    trailing: Text(p.exercise.pickEquipment(available).label, style: Theme.of(c).textTheme.bodySmall),
                    onTap: () => Navigator.pop(c, p.exercise),
                  ),
                const Divider(),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text('${kind ?? '전체'}${group != null ? ' · ${group!.label}' : ''} ${shown.length}개', style: Theme.of(c).textTheme.labelLarge),
              ),
              for (final e in shown)
                ListTile(
                  leading: ExerciseThumb(exerciseId: e.id, type: e.pickEquipment(available), size: 44),
                  title: Text(e.name),
                  subtitle: Text(e.emphasis.join(' · ')),
                  trailing: Text(e.pickEquipment(available).label, style: Theme.of(c).textTheme.bodySmall),
                  onTap: () => Navigator.pop(c, e),
                ),
              if (shown.isEmpty)
                const Padding(padding: EdgeInsets.all(16), child: Text('조건에 맞는 운동이 없습니다. 필터를 풀어 보세요.')),
              const SizedBox(height: 16),
            ],
          ),
        );
      }),
    );
    if (chosen == null || !context.mounted) return;
    await _applySwap(context, state, ex, chosen);
  }

  /// [ex] → [chosen]으로 바꾼다. 파트너 날이면 같이 바꿀지 나만 바꿀지 묻는다.
  Future<void> _applySwap(BuildContext context, AppState state, Exercise ex, Exercise chosen) async {
    if (!context.mounted) return;
    // 파트너 날: 같이 바꾸자고 제안(상대 앱에 바로 수락/거절 창) 또는 나만 바꾸기.
    final members = state.membersOf(plan);
    if (plan.partnerName != null && !pe.personal && !pe.warmup && members.isNotEmpty) {
      final names = members.map((m) => m.name).join('·');
      final mode = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('${ex.name} → ${chosen.name}'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'all'),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.group),
                title: const Text('같이 바꾸기'),
                subtitle: Text('내 루틴은 바로 바뀌고, $names 님 앱에 수락/거절을 묻는 창이 바로 떠요'),
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'mine'),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person),
                title: const Text('나만 바꾸기'),
                subtitle: Text('$names 님은 ${ex.name} 그대로, 나는 ${chosen.name}'),
              ),
            ),
          ],
        ),
      );
      if (mode == null) return;
      await state.swapExercise(plan, pe, chosen, mineOnly: mode == 'mine');
      if (mode == 'all' && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$names 님에게 바꾸기 제안을 보냈어요. 답하면 알려 드려요.')));
      }
      return;
    }
    await state.swapExercise(plan, pe, chosen);
  }
}

/// 교체 목록 필터용 기구 분류.
const _equipKinds = ['맨몸', '프리', '머신', '케이블', '유산소'];

IconData _equipKindIcon(String k) => switch (k) {
      '맨몸' => Icons.accessibility_new,
      '프리' => Icons.fitness_center,
      '머신' => Icons.precision_manufacturing_outlined,
      '케이블' => Icons.cable,
      _ => Icons.directions_run,
    };

String _equipKind(EquipmentType t) {
  switch (t) {
    case EquipmentType.bodyweight:
    case EquipmentType.pullUpBar:
    case EquipmentType.dipStation:
    case EquipmentType.captainsChair:
    case EquipmentType.romanChair:
      return '맨몸';
    case EquipmentType.cableMachine:
    case EquipmentType.functionalTrainer:
      return '케이블';
    default:
      if (t.category == EquipmentCategory.cardio) return '유산소';
      if (t.category == EquipmentCategory.freeWeight || t.category == EquipmentCategory.bench) return '프리';
      return '머신';
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.index,
    this.drop = false,
    required this.set,
    required this.unit,
    required this.showWeight,
    required this.editable,
    required this.onToggle,
    required this.onEdit,
    this.levelText,
    this.weightFactor = 1,
    this.weightSuffix = '',
    this.eachSide = false,
    this.planning = false,
  });

  final int index;

  /// 드랍세트(마지막 세트 뒤 무게만 내려 이어서 하는 세트).
  final bool drop;
  final SetEntry set;

  /// 기구별 '한쪽/양쪽' 표시 배율과 꼬리표(예: '한쪽').
  final double weightFactor;
  final String weightSuffix;

  /// 한쪽씩: 횟수 뒤에 '좌우 각각'.
  final bool eachSide;

  /// 앞으로 할 날: 체크 없이 처방만 고친다.
  final bool planning;
  final String unit;
  final bool showWeight;
  final bool editable;

  /// 유산소 강도 표시(예: '레벨 8').
  final String? levelText;
  final VoidCallback onToggle;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final changed = (set.doneReps != null && set.doneReps != set.targetReps) ||
        (set.doneWeight != null && set.doneWeight != set.targetWeight);
    final up = changed &&
        (set.effectiveReps > set.targetReps || set.effectiveWeight > set.targetWeight);

    return InkWell(
      onTap: editable ? onToggle : null,
      onLongPress: editable ? onEdit : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Checkbox(value: set.completed, onChanged: editable ? (_) => onToggle() : null),
            Text(drop ? '  ↳ 드랍' : '${index + 1}세트', style: text.bodyMedium?.copyWith(color: drop ? cs.primary : null, fontWeight: drop ? FontWeight.w600 : null)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${showWeight ? '${_fmt(set.effectiveWeight * weightFactor)}kg${weightSuffix.isEmpty ? '' : '($weightSuffix)'} × ' : ''}${set.effectiveReps}$unit${eachSide ? ' 좌우 각각' : ''}${levelText != null ? ' · $levelText' : ''}',
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  decoration: set.completed ? TextDecoration.lineThrough : null,
                  color: set.completed ? cs.onSurfaceVariant : cs.onSurface,
                ),
              ),
            ),
            if (changed)
              Icon(up ? Icons.trending_up : Icons.trending_down,
                  size: 18, color: up ? cs.primary : cs.error),
            if (editable || planning)
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: planning ? '처방 무게·횟수 바꾸기' : '실제 수행 입력',
                onPressed: onEdit,
              ),
          ],
        ),
      ),
    );
  }
}

/// 세트 추천 한 줄 + '적용'(남은 세트에 반영).
class _AdviceLine extends StatelessWidget {
  const _AdviceLine({required this.advice, required this.onApply});
  final SetAdvice advice;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = advice.up ? cs.onPrimaryContainer : cs.onErrorContainer;
    return Container(
      margin: const EdgeInsets.fromLTRB(40, 0, 4, 4),
      padding: const EdgeInsets.fromLTRB(10, 2, 2, 2),
      decoration: BoxDecoration(
        color: advice.up ? cs.primaryContainer : cs.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        Icon(Icons.lightbulb_outline, size: 16, color: fg),
        const SizedBox(width: 6),
        Expanded(child: Text(advice.message, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: fg, fontWeight: FontWeight.w600))),
        TextButton(onPressed: onApply, child: const Text('적용')),
      ]),
    );
  }
}

String _fmt(double w) =>
    w == w.roundToDouble() ? w.toInt().toString() : w.toStringAsFixed(1);

/// 오늘의 명언 배너.
/// 오늘의 한마디(테마 말투). 귀여운 테마면 마스코트 애옹이가 말풍선으로 말한다.
class ThemedQuoteBanner extends StatelessWidget {
  const ThemedQuoteBanner({super.key, required this.date, this.plan});
  final DateTime date;
  final DayPlan? plan;

  @override
  Widget build(BuildContext context) {
    final style = themeStyleOf(context);
    final quote = style.quoteFor(date);
    if (style.photo != null) return _PhotoQuoteBanner(style: style, quote: quote, plan: plan);
    if (style != AppThemeStyle.cute && style != AppThemeStyle.marine) return QuoteBanner(quote: quote);
    final hour = DateTime.now().hour;
    final mood = plan != null && plan!.isFinished
        ? MascotMood.cheer
        : plan == null || plan!.isRest
            ? MascotMood.sleep
            : (hour < 5 || hour >= 23)
                ? MascotMood.tired
                : MascotMood.happy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: MascotSays(
        text: quote,
        mood: mood,
        avatar: style == AppThemeStyle.marine ? const MarineHero(size: 76) : null,
        // 해병대: 빨간 명찰 색 말풍선에 흰 글씨(각진 느낌은 테마 모서리가 맡는다).
        bubbleColor: style == AppThemeStyle.marine ? Theme.of(context).colorScheme.primary : null,
        textColor: style == AppThemeStyle.marine ? Theme.of(context).colorScheme.onPrimary : null,
      ),
    );
  }
}

/// 상남자·해병대: 가공한 실사 배경 위에 오늘의 한마디(해병대는 악병장이 함께).
class _PhotoQuoteBanner extends StatelessWidget {
  const _PhotoQuoteBanner({required this.style, required this.quote, this.plan});
  final AppThemeStyle style;
  final String quote;
  final DayPlan? plan;

  @override
  Widget build(BuildContext context) {
    final marine = style == AppThemeStyle.marine;
    final accent = marine ? const Color(0xFFFFD24D) : const Color(0xFFFF7A3D);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(style.radius.clamp(4.0, 16.0)),
        child: SizedBox(
          height: 118,
          child: Stack(fit: StackFit.expand, children: [
            Image.asset(style.photo!, fit: BoxFit.cover, alignment: Alignment.centerRight),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Color(0xE6000000), Color(0x99000000), Color(0x00000000)],
                  stops: [0.0, 0.5, 0.9],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 12, marine ? 112 : 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(width: 26, height: 3, color: accent),
                const SizedBox(height: 8),
                Text(
                  quote,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.3,
                      shadows: [Shadow(color: Colors.black87, blurRadius: 6)]),
                ),
              ]),
            ),
            if (marine) const Positioned(right: -10, bottom: -6, child: MarineHero(size: 132)),
          ]),
        ),
      ),
    );
  }
}

class QuoteBanner extends StatelessWidget {
  const QuoteBanner({super.key, required this.quote});
  final String quote;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.format_quote, size: 18, color: cs.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(quote,
                style: text.bodyMedium?.copyWith(color: cs.onTertiaryContainer, fontStyle: FontStyle.italic)),
          ),
        ],
      ),
    );
  }
}


/// 운동을 이미 시작한 날 루틴을 다시 만들려 할 때 한 번 더 확인한다.
/// 시작 전이면 바로 true.
Future<bool> confirmRebuildIfStarted(BuildContext context, DayPlan? plan) async {
  final state = context.read<AppState>();
  if (!state.isStarted(plan)) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('이미 운동을 시작했어요'),
      content: const Text('지금 다시 만들면 체크한 세트와 입력한 기록이 사라집니다. 📌 고정한 운동만 남아요.\n그래도 다시 만들까요?'),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('그대로 두기')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('그래도 다시 만들기')),
      ],
    ),
  );
  return ok == true;
}


/// 유산소 세부 기록(거리·페이스·심박 등) 칩 + 스플릿 보기.
class _CardioStatsLine extends StatelessWidget {
  const _CardioStatsLine({required this.stats});
  final CardioStats stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final chips = cardioStatChips(stats);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final c in chips)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(8)),
                child: Text(c, style: text.bodySmall?.copyWith(color: cs.onSecondaryContainer, fontWeight: FontWeight.w600)),
              ),
          ],
        ),
        if (stats.splits.isNotEmpty)
          TextButton(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('스플릿'),
                content: SizedBox(
                  width: double.maxFinite,
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (var i = 0; i < stats.splits.length; i++)
                        Row(children: [
                          SizedBox(width: 28, child: Text('${i + 1}', style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant))),
                          Expanded(child: Text(stats.splits[i].distanceKm != null ? '${stats.splits[i].distanceKm!.toStringAsFixed(2)}km' : '1km')),
                          Expanded(child: Text(stats.splits[i].sec == null ? '' : formatDuration(stats.splits[i].sec!))),
                          Expanded(child: Text(stats.splits[i].paceSec == null ? '' : '${formatPace(stats.splits[i].paceSec!)}/km')),
                          SizedBox(width: 60, child: Text(stats.splits[i].hr == null ? '' : '${stats.splits[i].hr}bpm', textAlign: TextAlign.right)),
                        ]),
                    ],
                  ),
                ),
                actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('닫기'))],
              ),
            ),
            child: Text('스플릿 ${stats.splits.length}개 보기', style: text.bodySmall),
          ),
        if (stats.source != null)
          Text(stats.source!, style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant, fontSize: 10)),
      ]),
    );
  }
}

/// 장비로 올린 무게 한 줄. 예) "🛡 복압 벨트·스트랩 착용 · 무게 +10%".
String _gearLine(AppState state, PlannedExercise pe) {
  final u = state.currentUser;
  final ex = exerciseById(pe.exerciseId);
  var names = '장비';
  if (u != null && ex != null) {
    final c = u.cautions.difference(u.injuries);
    final list = {...gearFor(ex, u.gear), ...gearEasing(ex, u.gear, c)}.map((g) => g.label).toList();
    if (list.isNotEmpty) names = list.join('·');
  }
  return '🛡 $names 착용 · 무게 +${pe.gearPct}%';
}
