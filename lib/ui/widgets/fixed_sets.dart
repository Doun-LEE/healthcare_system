import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/catalog.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';

const _days = ['월', '화', '수', '목', '금', '토', '일'];

String _dayText(FixedSet f) => f.weekdays.isEmpty ? '매 운동일' : ([...f.weekdays]..sort()).map((d) => _days[d - 1]).join('·');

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
            '늘 하는 운동 묶음(예: 내 복근 루틴)을 정해 두면 운동일마다 넣어요. 같은 부위 자동 운동은 이걸로 대신하고, 다른 부위는 그대로 짜 줘요.',
            style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          for (final f in u.fixedSets)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(f.name, style: TextStyle(color: f.on ? null : cs.onSurfaceVariant)),
              subtitle: Text(
                '${_dayText(f)} · ${f.exerciseIds.map((id) => exerciseById(id)?.name ?? id).join(', ')}',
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

/// 고정 세트 만들기·고치기.
Future<void> editFixedSet(BuildContext context, {FixedSet? existing}) async {
  final state = context.read<AppState>();
  final name = TextEditingController(text: existing?.name ?? '');
  final ids = <String>[...?existing?.exerciseIds];
  final days = <int>{...?existing?.weekdays};
  var replace = existing?.replaceGroup ?? true;
  var query = '';
  MuscleGroup? group = MuscleGroup.abs;
  final result = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final text = Theme.of(c).textTheme;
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
            Text('하는 날', style: text.labelLarge),
            Wrap(spacing: 4, children: [
              ChoiceChip(label: const Text('매 운동일'), selected: days.isEmpty, onSelected: (_) => setState(days.clear)),
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(_days[d - 1]),
                  selected: days.contains(d),
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) => setState(() => v ? days.add(d) : days.remove(d)),
                ),
            ]),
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
    await state.saveFixedSet(FixedSet(
      id: existing?.id ?? 'fs${DateTime.now().millisecondsSinceEpoch}',
      name: name.text.trim().isEmpty ? '내 고정 세트' : name.text.trim(),
      exerciseIds: ids,
      weekdays: days,
      replaceGroup: replace,
      on: existing?.on ?? true,
    ));
  }
}
