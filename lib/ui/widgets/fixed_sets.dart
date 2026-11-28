import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/catalog.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';

String _modeText(FixedSet f) => f.on ? '매 운동일 자동' : '불러올 때만';

/// 내 정보: 내 고정 세트(늘 하는 운동 묶음) 목록·만들기.
class FixedSetsCard extends StatelessWidget {
  const FixedSetsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final u = state.currentUser;
    if (u == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('📌', style: TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Expanded(child: Text('내 고정 세트', style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
            TextButton.icon(onPressed: () => editFixedSet(context), icon: const Icon(Icons.add), label: const Text('만들기')),
          ]),
          Text(
            '자주 하는 운동 묶음(예: 내 복근 루틴)을 만들어 두고, 그 날 루틴의 부위 카드에서 \'📌 내 세트\'로 불러와요. 같은 부위 자동 운동은 이걸로 대신하고, 다른 부위는 그대로 짜 줘요. 스위치를 켜면 운동일마다 자동으로 넣어요.',
            style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          for (final f in u.fixedSets)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(f.name, style: TextStyle(color: f.on ? null : cs.onSurfaceVariant)),
              subtitle: Text(
                '${_modeText(f)} · ${f.exerciseIds.map((id) => exerciseById(id)?.name ?? id).join(', ')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Switch(
                value: f.on,
                onChanged: (v) {
                  f.on = v;
                  state.saveFixedSet(f);
                },
              ),
              onTap: () => editFixedSet(context, existing: f),
            ),
        ]),
      ),
    );
  }
}

/// 고정 세트 만들기·고치기. 저장하면 그 세트, 아니면 null.
Future<FixedSet?> editFixedSet(BuildContext context, {FixedSet? existing, MuscleGroup? initialGroup}) async {
  final state = context.read<AppState>();
  final name = TextEditingController(text: existing?.name ?? '');
  final ids = <String>[...?existing?.exerciseIds];
  var auto = existing?.on ?? false;
  var replace = existing?.replaceGroup ?? true;
  var query = '';
  MuscleGroup? group = initialGroup ?? MuscleGroup.abs;
  final result = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final list = exerciseCatalog
          .where((e) => !e.activity && !e.warmupOnly)
          .where((e) => query.isNotEmpty || group == null || (group == MuscleGroup.cardio ? e.loadType == LoadType.cardio : e.group == group && e.loadType != LoadType.cardio))
          .where((e) => exerciseMatches(e, query))
          .toList();
      return AlertDialog(
        title: Text(existing == null ? '고정 세트 만들기' : '고정 세트 고치기'),
        content: SizedBox(
          width: double.maxFinite,
          height: 520,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: '이름 (예: 내 복근 루틴)', isDense: true)),
            const SizedBox(height: 8),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: auto,
              onChanged: (v) => setState(() => auto = v),
              title: const Text('매 운동일 자동으로 넣기'),
              subtitle: const Text('끄면 그 날 부위 카드에서 불러올 때만'),
            ),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: replace,
              onChanged: (v) => setState(() => replace = v),
              title: const Text('같은 부위 자동 운동은 빼기'),
              subtitle: const Text('끄면 자동 운동에 이 세트를 더해요'),
            ),
            if (ids.isNotEmpty)
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final id in ids)
                  InputChip(
                    label: Text(exerciseById(id)?.name ?? id),
                    visualDensity: VisualDensity.compact,
                    onDeleted: () => setState(() => ids.remove(id)),
                  ),
              ]),
            const SizedBox(height: 6),
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '운동 검색 (예: 크런치, 레그레이즈)', isDense: true),
              onChanged: (v) => setState(() => query = v.trim()),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final g in MuscleGroup.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      label: Text(g.label),
                      selected: group == g,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => group = group == g ? null : g),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: ListView(children: [
                for (final e in list)
                  CheckboxListTile(
                    dense: true,
                    value: ids.contains(e.id),
                    title: Text(e.name),
                    subtitle: Text('${e.group.label} · ${e.emphasis.take(2).join(' · ')}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    onChanged: (v) => setState(() => v == true ? ids.add(e.id) : ids.remove(e.id)),
                  ),
              ]),
            ),
          ]),
        ),
        actions: [
          if (existing != null) TextButton(onPressed: () => Navigator.pop(c, 'delete'), child: const Text('지우기')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
          FilledButton(onPressed: ids.isEmpty ? null : () => Navigator.pop(c, 'save'), child: const Text('저장')),
        ],
      );
    }),
  );
  if (result == 'delete' && existing != null) {
    await state.deleteFixedSet(existing.id);
  } else if (result == 'save') {
    final f = FixedSet(
      id: existing?.id ?? 'fs${DateTime.now().millisecondsSinceEpoch}',
      name: name.text.trim().isEmpty ? '내 고정 세트' : name.text.trim(),
      exerciseIds: ids,
      replaceGroup: replace,
      on: auto,
    );
    await state.saveFixedSet(f);
    return f;
  }
  return null;
}

/// 그 날 루틴에 내 세트 불러오기/빼기. [group]이 있으면 그 부위 세트를 위에.
Future<void> showFixedSetPicker(BuildContext context, DayPlan plan, {MuscleGroup? group}) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => _SetPicker(date: dateOnly(plan.date), group: group),
  );
}

class _SetPicker extends StatelessWidget {
  const _SetPicker({required this.date, this.group});
  final DateTime date;
  final MuscleGroup? group;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final u = state.currentUser;
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final sets = [...?u?.fixedSets];
    if (group != null) {
      sets.sort((a, b) => (AppState.fixedSetGroups(b).contains(group) ? 1 : 0) - (AppState.fixedSetGroups(a).contains(group) ? 1 : 0));
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('📌 ${date.month}/${date.day} 내 세트 불러오기', style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
          Text('고르면 그 부위 자동 운동 대신 내 세트로 바꿔요. 다시 누르면 빼고 원래대로.', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 6),
          if (sets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('아직 만든 세트가 없어요.', style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final f in sets)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: state.fixedSetOnDay(f, date),
                  onChanged: f.on ? null : (_) => state.toggleFixedSetOnDay(f, date),
                  title: Text(f.name),
                  subtitle: Text(
                    '${f.on ? '매 운동일 자동 · ' : ''}${AppState.fixedSetGroups(f).map((g) => g.label).join('·')} · ${f.exerciseIds.map((id) => exerciseById(id)?.name ?? id).join(', ')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ]),
          ),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('새 세트 만들기'),
            onPressed: () async {
              final f = await editFixedSet(context, initialGroup: group);
              if (f != null && !f.on) await state.toggleFixedSetOnDay(f, date);
            },
          ),
        ]),
      ),
    );
  }
}
