import 'package:flutter/material.dart';

import '../../data/catalog.dart';
import '../../models/models.dart';

/// 기구로 하는 운동을 직접 등록: 이름·부위·자극 부위·복합/고립.
/// 돌려주는 값: 저장하면 운동, '등록 안 함'이면 (null, true), 취소면 null.
Future<(CustomMove?, bool)?> customMoveDialog(BuildContext context, {CustomMove? initial, String defaultName = ''}) {
  final name = TextEditingController(text: initial?.name ?? defaultName);
  var group = initial?.group;
  final muscles = <String>[...?initial?.emphasis];
  var compound = initial?.compound ?? false;
  final extra = TextEditingController();
  return showDialog<(CustomMove?, bool)>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final text = Theme.of(c).textTheme;
      final choices = [...?muscleChoices[group], ...muscles.where((m) => !(muscleChoices[group]?.contains(m) ?? false))];
      return AlertDialog(
        title: const Text('이 기구로 하는 운동 등록'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: '운동 이름 (예: 와이드 체스트 프레스)')),
              const SizedBox(height: 12),
              Text('어느 부위 운동?', style: text.labelLarge),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final g in muscleChoices.keys)
                  ChoiceChip(
                    label: Text(g.label),
                    selected: group == g,
                    onSelected: (_) => setState(() {
                      if (group != g) muscles.removeWhere((m) => !(muscleChoices[g]?.contains(m) ?? false));
                      group = g;
                    }),
                  ),
              ]),
              if (group != null) ...[
                const SizedBox(height: 12),
                Text('어디가 먹나요? (여러 개)', style: text.labelLarge),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final m in choices)
                    FilterChip(
                      label: Text(m),
                      selected: muscles.contains(m),
                      onSelected: (_) => setState(() => muscles.contains(m) ? muscles.remove(m) : muscles.add(m)),
                    ),
                ]),
                TextField(
                  controller: extra,
                  decoration: InputDecoration(
                    hintText: '목록에 없으면 적고 + (예: 전거근)',
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: () => setState(() {
                        final v = extra.text.trim();
                        if (v.isNotEmpty && !muscles.contains(v)) muscles.add(v);
                        extra.clear();
                      }),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('여러 관절 (프레스·로우·스쿼트)')),
                    ButtonSegment(value: false, label: Text('한 관절 (플라이·컬·익스텐션)')),
                  ],
                  selected: {compound},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => compound = s.first),
                ),
              ],
            ]),
          ),
        ),
        actions: [
          if (initial != null) TextButton(onPressed: () => Navigator.pop(c, (null, true)), child: const Text('등록 안 함')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
          FilledButton(
            onPressed: group == null
                ? null
                : () => Navigator.pop(c, (CustomMove(name: name.text.trim(), group: group!, emphasis: List.of(muscles), compound: compound), false)),
            child: const Text('저장'),
          ),
        ],
      );
    }),
  );
}
