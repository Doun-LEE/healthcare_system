import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../data/catalog.dart';
import 'app_sheet.dart';

/// 실제 수행 무게·횟수를 위아래로 돌려서 고르는 휠 입력.
/// 무게는 기구 단위(바벨 2.5 / 덤벨 1 / 머신 5kg)로, 횟수는 1씩 움직인다.
/// 키보드로 넣은 무게가 칸에 없으면 그 값을 휠에 칸으로 끼워 넣어 그대로 보여 준다.
class SetEditorSheet extends StatefulWidget {
  const SetEditorSheet({
    super.key,
    required this.title,
    required this.targetReps,
    required this.targetWeight,
    required this.initialReps,
    required this.initialWeight,
    required this.weightStep,
    required this.unit,
    required this.showWeight,
    this.levelSpec,
    this.initialLevel,
    this.initialSpeed,
    this.maxReps = 999,
    this.onlyThis,
  });

  /// null이 아니면 '이 세트만' 스위치를 보여 준다(처방 바꾸기). 결과는 [lastOnlyThis]로.
  final bool? onlyThis;

  /// 마지막으로 저장할 때 '이 세트만'이 켜져 있었는지.
  static bool lastOnlyThis = false;

  final String title;
  final CardioLevelSpec? levelSpec;

  /// 횟수(유산소는 분) 휠의 최대값.
  final int maxReps;
  final int? initialLevel;
  final int? initialSpeed;
  final int targetReps;
  final double targetWeight;
  final int initialReps;
  final double initialWeight;
  final double weightStep;
  final String unit;
  final bool showWeight;

  /// 저장하면 (reps, weight, level, speed), 취소하면 null.
  static Future<(int, double, int?, int?)?> show(
    BuildContext context, {
    required String title,
    required int targetReps,
    required double targetWeight,
    required int initialReps,
    required double initialWeight,
    required double weightStep,
    required String unit,
    required bool showWeight,
    CardioLevelSpec? levelSpec,
    int? initialLevel,
    int? initialSpeed,
    int maxReps = 999,
    bool? onlyThis,
  }) =>
      showAppSheet<(int, double, int?, int?)>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => SetEditorSheet(
          title: title,
          targetReps: targetReps,
          targetWeight: targetWeight,
          initialReps: initialReps,
          initialWeight: initialWeight,
          weightStep: weightStep,
          unit: unit,
          showWeight: showWeight,
          levelSpec: levelSpec,
          initialLevel: initialLevel,
          initialSpeed: initialSpeed,
          maxReps: maxReps,
          onlyThis: onlyThis,
        ),
      );

  @override
  State<SetEditorSheet> createState() => _SetEditorSheetState();
}

class _SetEditorSheetState extends State<SetEditorSheet> {
  int get _maxReps => widget.maxReps;
  late int _reps;
  /// 휠에 보이는 무게들(기구 단위 칸 + 직접 넣은 값).
  late List<double> _grid;
  late int _weightIdx;
  /// 코드로 휠을 옮기는 동안엔 휠 이벤트를 무시한다(지나가는 칸으로 값이 바뀌지 않게).
  bool _moving = false;
  late bool _onlyThis = widget.onlyThis ?? false;
  late final FixedExtentScrollController _repsCtrl;
  late final FixedExtentScrollController _weightCtrl;
  late int _level;
  late final FixedExtentScrollController _levelCtrl;
  late int _speed;
  late final FixedExtentScrollController _speedCtrl;
  CardioLevelSpec? get _spec => widget.levelSpec;
  CardioLevelSpec? get _spec2 => widget.levelSpec?.second;

  double get _step => widget.weightStep > 0 ? widget.weightStep : 2.5;

  @override
  void initState() {
    super.initState();
    _grid = [for (var i = 0; i <= (400 / _step).round(); i++) _r(i * _step)];
    _reps = widget.initialReps.clamp(0, _maxReps);
    _weightIdx = _ensure(widget.initialWeight);
    _repsCtrl = FixedExtentScrollController(initialItem: _reps);
    _weightCtrl = FixedExtentScrollController(initialItem: _weightIdx);
    final sp = _spec;
    _level = sp == null ? 0 : (widget.initialLevel ?? sp.min).clamp(sp.min, sp.max);
    _levelCtrl = FixedExtentScrollController(initialItem: sp == null ? 0 : _level - sp.min);
    final s2 = _spec2;
    _speed = s2 == null ? 0 : (widget.initialSpeed ?? s2.min).clamp(s2.min, s2.max);
    _speedCtrl = FixedExtentScrollController(initialItem: s2 == null ? 0 : _speed - s2.min);
  }

  @override
  void dispose() {
    _repsCtrl.dispose();
    _weightCtrl.dispose();
    _levelCtrl.dispose();
    _speedCtrl.dispose();
    super.dispose();
  }

  double get _weight => _grid[_weightIdx];

  static double _r(double v) => (v * 1000).roundToDouble() / 1000;

  /// [w]가 휠에 있으면 그 칸, 없으면 끼워 넣고 그 칸 번호.
  int _ensure(double w) {
    final v = _r(w.clamp(0, 999).toDouble());
    final i = _grid.indexWhere((x) => (x - v).abs() < 0.001);
    if (i >= 0) return i;
    final at = _grid.indexWhere((x) => x > v);
    final idx = at < 0 ? _grid.length : at;
    _grid.insert(idx, v);
    return idx;
  }

  /// 무게를 [w]로 맞추고 휠도 그 칸으로 옮긴다.
  void _setWeight(double w) {
    final idx = _ensure(w);
    setState(() => _weightIdx = idx);
    _moving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_weightCtrl.hasClients) _weightCtrl.jumpToItem(idx);
      _moving = false;
    });
  }

  String _fmt(double w) =>
      w == w.roundToDouble() ? w.toInt().toString() : w.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final upW = _weight > widget.targetWeight;
    final upR = _reps > widget.targetReps;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.title, style: text.titleMedium),
                Text(
                  '처방: ${widget.showWeight ? '${_fmt(widget.targetWeight)}kg × ' : ''}${widget.targetReps}${widget.unit}',
                  style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ]),
            ),
            IconButton(
              tooltip: '숫자 직접 입력',
              icon: const Icon(Icons.keyboard_alt_outlined),
              onPressed: _directInput,
            ),
          ]),
          const SizedBox(height: 4),
          SizedBox(
            height: 150,
            child: Row(
              children: [
                if (widget.showWeight)
                  Expanded(
                    child: _Wheel(
                      label: 'kg',
                      controller: _weightCtrl,
                      count: _grid.length,
                      selected: _weightIdx,
                      highlight: upW ? cs.primary : null,
                      itemText: (i) => _fmt(_grid[i]),
                      onChanged: (i) {
                        if (!_moving) setState(() => _weightIdx = i);
                      },
                    ),
                  ),
                if (widget.showWeight)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text('×', style: text.headlineSmall),
                  ),
                Expanded(
                  child: _Wheel(
                    label: widget.unit,
                    controller: _repsCtrl,
                    count: _maxReps + 1,
                    selected: _reps,
                    highlight: upR ? cs.primary : null,
                    itemText: (i) => '$i',
                    onChanged: (i) => setState(() => _reps = i),
                  ),
                ),
                if (_spec != null) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text('·', style: text.headlineSmall),
                  ),
                  Expanded(
                    child: _Wheel(
                      label: _spec!.label,
                      controller: _levelCtrl,
                      count: _spec!.max - _spec!.min + 1,
                      selected: _level - _spec!.min,
                      highlight: widget.initialLevel != null && _level > widget.initialLevel! ? cs.primary : null,
                      itemText: (i) => '${_spec!.show(i + _spec!.min)}${_spec!.unit}',
                      onChanged: (i) => setState(() => _level = i + _spec!.min),
                    ),
                  ),
                ],
                if (_spec2 != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Wheel(
                      label: _spec2!.label,
                      controller: _speedCtrl,
                      count: _spec2!.max - _spec2!.min + 1,
                      selected: _speed - _spec2!.min,
                      highlight: widget.initialSpeed != null && _speed > widget.initialSpeed! ? cs.primary : null,
                      itemText: (i) => _spec2!.show(i + _spec2!.min),
                      onChanged: (i) => setState(() => _speed = i + _spec2!.min),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (widget.showWeight) ...[
                _Nudge(label: '-${_fmt(_step)}', onTap: () => _setWeight(((_weight - _step) / _step).round() * _step < 0 ? 0 : ((_weight - _step) / _step).round() * _step)),
                const SizedBox(width: 6),
                _Nudge(label: '+${_fmt(_step)}', onTap: () => _setWeight(((_weight + _step) / _step).round() * _step)),
                const Spacer(),
              ],
              _Nudge(label: '-1', onTap: () => _jumpR(_reps - 1)),
              const SizedBox(width: 6),
              _Nudge(label: '+1', onTap: () => _jumpR(_reps + 1)),
            ],
          ),
          if (widget.onlyThis != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('이 세트만 바꾸기'),
              subtitle: Text(_onlyThis ? '다른 세트는 그대로' : '꺼 두면 다른 세트도 같은 만큼 바뀌어요'),
              value: _onlyThis,
              onChanged: (v) => setState(() => _onlyThis = v),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              OutlinedButton(
                onPressed: () {
                  _jumpR(widget.targetReps);
                  if (widget.showWeight) _setWeight(widget.targetWeight);
                },
                child: const Text('처방대로'),
              ),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
              const SizedBox(width: 4),
              FilledButton.icon(
                onPressed: () {
                  SetEditorSheet.lastOnlyThis = _onlyThis;
                  Navigator.pop(context, (_reps, widget.showWeight ? _weight : 0.0, _spec == null ? null : _level, _spec2 == null ? null : _speed));
                },
                icon: const Icon(Icons.check),
                label: const Text('저장'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _jumpR(int i) {
    final v = i.clamp(0, _maxReps);
    _repsCtrl.animateToItem(v, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
    setState(() => _reps = v);
  }

  void _jumpL(int level) {
    final sp = _spec;
    if (sp == null) return;
    final v = level.clamp(sp.min, sp.max);
    _levelCtrl.animateToItem(v - sp.min, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
    setState(() => _level = v);
  }

  void _jumpS(int speed) {
    final sp = _spec2;
    if (sp == null) return;
    final v = speed.clamp(sp.min, sp.max);
    _speedCtrl.animateToItem(v - sp.min, duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
    setState(() => _speed = v);
  }

  /// 휠 대신 키보드로 입력. 입력한 값은 휠에도 반영된다.
  Future<void> _directInput() async {
    final wCtrl = TextEditingController(text: widget.showWeight ? _fmt(_weight) : '');
    final rCtrl = TextEditingController(text: '$_reps');
    final lCtrl = TextEditingController(text: _spec == null ? '' : '$_level');
    final sCtrl = TextEditingController(text: _spec2 == null ? '' : _spec2!.show(_speed));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('직접 입력'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.showWeight)
            TextField(
              controller: wCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '무게 (kg)'),
            ),
          TextField(
            controller: rCtrl,
            autofocus: !widget.showWeight,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: widget.unit == '분' ? '시간 (분)' : '횟수 (${widget.unit})'),
          ),
          if (_spec != null)
            TextField(
              controller: lCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: '${_spec!.label} (${_spec!.min}~${_spec!.max})'),
            ),
          if (_spec2 != null)
            TextField(
              controller: sCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: '${_spec2!.label} (${_spec2!.show(_spec2!.min)}~${_spec2!.show(_spec2!.max)})'),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('적용')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final w = double.tryParse(wCtrl.text.trim());
    if (widget.showWeight && w != null) _setWeight(w);
    final r = int.tryParse(rCtrl.text.trim());
    if (r != null) _jumpR(r);
    final l = int.tryParse(lCtrl.text.trim());
    if (l != null) _jumpL(l);
    final sv = _spec2?.parse(sCtrl.text);
    if (sv != null) _jumpS(sv);
  }
}

class _Wheel extends StatelessWidget {
  const _Wheel({
    required this.label,
    required this.controller,
    required this.count,
    required this.selected,
    required this.itemText,
    required this.onChanged,
    this.highlight,
  });

  final String label;
  final FixedExtentScrollController controller;
  final int count;
  final int selected;
  final String Function(int) itemText;
  final void Function(int) onChanged;
  final Color? highlight;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          height: 44,
          decoration: BoxDecoration(
            color: (highlight ?? cs.primary).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        CupertinoPicker.builder(
          scrollController: controller,
          itemExtent: 44,
          magnification: 1.1,
          useMagnifier: true,
          squeeze: 1.1,
          selectionOverlay: const SizedBox.shrink(),
          onSelectedItemChanged: onChanged,
          childCount: count,
          itemBuilder: (_, i) => Center(
            child: Text(
              itemText(i),
              style: TextStyle(
                fontSize: 24,
                fontWeight: i == selected ? FontWeight.bold : FontWeight.normal,
                color: i == selected ? (highlight ?? cs.onSurface) : cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Positioned(
          right: 8,
          child: Text(label, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
        ),
      ],
    );
  }
}

class _Nudge extends StatelessWidget {
  const _Nudge({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(56, 36),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          visualDensity: VisualDensity.compact,
        ),
        child: Text(label),
      );
}
