import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/brands.dart';
import '../models/models.dart';
import '../services/chat.dart';
import '../services/cloud_sync.dart';
import '../services/partner.dart';
import '../services/routine_share.dart';
import '../state/app_state.dart';
import 'widgets/app_sheet.dart';

/// 친구 루틴 공유: 친구를 눌러 바로 보내기 / 받은 루틴·친구 루틴에서 바로 불러오기.

/// 루틴을 넣을 날짜 고르기(오늘·내일·날짜 선택).
Future<DateTime?> pickRoutineDate(BuildContext context) {
  final t = dateOnly(DateTime.now());
  return showAppSheet<DateTime>(
    context: context,
    builder: (c) => Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text('어느 날 루틴으로 넣을까요?', style: Theme.of(c).textTheme.titleMedium),
      ),
      ListTile(leading: const Icon(Icons.today), title: const Text('오늘'), onTap: () => Navigator.pop(c, t)),
      ListTile(
        leading: const Icon(Icons.event),
        title: const Text('내일'),
        onTap: () => Navigator.pop(c, t.add(const Duration(days: 1))),
      ),
      ListTile(
        leading: const Icon(Icons.calendar_month),
        title: const Text('날짜 선택'),
        onTap: () async {
          final d = await showDatePicker(
            context: c,
            initialDate: t,
            firstDate: t,
            lastDate: t.add(const Duration(days: 60)),
          );
          if (c.mounted) Navigator.pop(c, d);
        },
      ),
    ]),
  );
}

void _snack(BuildContext context, String msg) {
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

String _doneMsg(DateTime date, DayPlan? plan) => plan == null
    ? '${date.month}/${date.day}에는 넣을 수 없어요(이미 끝낸 날이거나 루틴을 읽지 못함).'
    : '${date.month}/${date.day}에 "${plan.title}" ${plan.exercises.length}개 운동을 넣었어요. 무게는 내 기준이에요.';

/// 받은 공유 코드를 날짜를 골라 불러온다. [date]가 있으면 그 날로 바로.
/// 내 헬스장에 없는 기구가 있으면 먼저 브랜드·모델을 물어 헬스장에 추가한다.
Future<void> importCode(BuildContext context, String code, {DateTime? date}) async {
  final state = context.read<AppState>();
  final d = date ?? await pickRoutineDate(context);
  if (d == null || !context.mounted) return;
  final added = await _addMissingEquipment(context, code, d);
  if (!context.mounted) return;
  final plan = await state.importRoutine(code, d);
  if (context.mounted) _snack(context, '${_doneMsg(d, plan)}${added > 0 && plan != null ? ' 기구 $added개를 헬스장에 추가했어요.' : ''}');
}

/// 친구 프로필에서 본 루틴을 불러온다.
Future<void> importPartnerPlanUi(BuildContext context, PartnerPlan p, String fromName, {DateTime? date}) =>
    importCode(context, encodePartnerPlan(p, from: fromName), date: date);

/// 루틴에 내 헬스장에 없는 기구가 있으면, 종류마다 어느 브랜드의 어떤 머신인지 물어 추가한다. 추가한 개수.
Future<int> _addMissingEquipment(BuildContext context, String code, DateTime date) async {
  final state = context.read<AppState>();
  final (gym, types) = state.missingEquipmentFor(code, date);
  if (gym == null || types.isEmpty) return 0;
  final picks = await showDialog<List<(EquipmentType, String?, BrandModel?)>>(
    context: context,
    builder: (_) => _MissingEquipmentDialog(gymName: gym.name, types: types),
  );
  if (picks == null) return 0;
  for (final (t, brand, m) in picks) {
    if (m == null) {
      // 브랜드만 알면 이름은 '브랜드 + 종류'로.
      final b = brandByKey(brand);
      await state.addEquipment(gym.id, t, brand: brand, name: b == null ? null : '${b.badgeName} ${t.label}');
    } else {
      await state.addEquipment(gym.id, m.type,
          name: m.name,
          mechanism: m.mechanism,
          brand: brand,
          extraTypes: m.extra.isEmpty ? null : List.of(m.extra),
          weightBasis: m.perSide ? 'perSide' : null,
          emptyKg: m.emptyKg);
    }
  }
  return picks.length;
}

/// 없는 기구마다: 추가할지 + 브랜드(앱에 등록된 브랜드 중) + 모델.
class _MissingEquipmentDialog extends StatefulWidget {
  const _MissingEquipmentDialog({required this.gymName, required this.types});
  final String gymName;
  final List<EquipmentType> types;

  @override
  State<_MissingEquipmentDialog> createState() => _MissingEquipmentDialogState();
}

class _MissingEquipmentDialogState extends State<_MissingEquipmentDialog> {
  late final _on = {for (final t in widget.types) t: true};
  final _brand = <EquipmentType, String?>{};
  final _model = <EquipmentType, BrandModel?>{};

  List<EquipmentBrand> _brandsFor(EquipmentType t) => equipmentBrands.where((b) => b.models.any((m) => m.type == t)).toList();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('헬스장에 없는 기구'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(shrinkWrap: true, children: [
          Text('이 루틴에 ${widget.gymName}에 등록 안 된 기구가 있어요. 추가하면 그 기구로 루틴이 짜여요. 어느 브랜드의 어떤 머신인지 골라 주세요.', style: text.bodySmall),
          for (final t in widget.types) ...[
            const Divider(),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _on[t],
              title: Text(t.label),
              subtitle: const Text('헬스장에 추가'),
              onChanged: (v) => setState(() => _on[t] = v ?? false),
            ),
            if (_on[t]!) ...[
              DropdownButtonFormField<String?>(
                initialValue: _brand[t],
                isExpanded: true,
                decoration: const InputDecoration(labelText: '브랜드', isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('모름 / 기본')),
                  for (final b in _brandsFor(t)) DropdownMenuItem(value: b.key, child: Text(b.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() {
                  _brand[t] = v;
                  final ms = brandByKey(v)?.models.where((m) => m.type == t).toList() ?? const [];
                  _model[t] = ms.length == 1 ? ms.first : null;
                }),
              ),
              if (_brand[t] != null)
                DropdownButtonFormField<BrandModel?>(
                  key: ValueKey('model-${t.name}-${_brand[t]}'),
                  initialValue: _model[t],
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '머신', isDense: true),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('모름')),
                    for (final m in brandByKey(_brand[t])!.models.where((m) => m.type == t))
                      DropdownMenuItem(value: m, child: Text(m.name, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _model[t] = v),
                ),
            ],
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('추가 안 함')),
        FilledButton(
          onPressed: () => Navigator.pop(context, [
            for (final t in widget.types)
              if (_on[t]!)
                (t, _brand[t], _model[t]),
          ]),
          child: const Text('추가하고 불러오기'),
        ),
      ],
    );
  }
}

/// 공유 버튼: 친구를 누르면 채팅으로 바로 보낸다. 다른 앱(카톡 등)으로 보내기도 남겨 둔다.
Future<void> shareRoutineSheet(BuildContext context, DayPlan plan) async {
  final state = context.read<AppState>();
  final friends = state.cloudSignedIn ? state.partners.where((p) => !p.pending).toList() : <PartnerLink>[];
  final pick = await showAppSheet<Object>(
    context: context,
    isScrollControlled: true,
    builder: (c) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.7),
      child: ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text('루틴 공유 · ${plan.displayTitle}', style: Theme.of(c).textTheme.titleMedium),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            friends.isEmpty ? '친구를 추가하면 눌러서 바로 보낼 수 있어요.' : '친구를 누르면 바로 보내져요. 받은 친구는 채팅이나 "친구 루틴 불러오기"에서 바로 불러와요.',
            style: Theme.of(c).textTheme.bodySmall,
          ),
        ),
        for (final f in friends)
          ListTile(
            leading: CircleAvatar(child: Text(f.display.characters.first)),
            title: Text(f.display),
            trailing: const Icon(Icons.send),
            onTap: () => Navigator.pop(c, f),
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.ios_share),
          title: const Text('카톡 등 다른 앱으로 (코드)'),
          onTap: () => Navigator.pop(c, 'other'),
        ),
      ]),
    ),
  );
  if (pick == null || !context.mounted) return;
  if (pick is PartnerLink) {
    String msg;
    try {
      await state.shareRoutineTo(pick, plan);
      msg = '${pick.display}에게 루틴을 보냈어요.';
    } catch (e) {
      msg = '보내지 못했어요: $e';
    }
    if (context.mounted) _snack(context, msg);
    return;
  }
  final code = state.shareCode(plan);
  final text = '[FitRoutine] ${plan.displayTitle} · ${plan.exercises.length}개 운동\n'
      '앱에서 "루틴 불러오기"에 아래 코드를 붙여넣으세요.\n$code';
  await Clipboard.setData(ClipboardData(text: text));
  try {
    await SharePlus.instance.share(ShareParams(text: text, subject: 'FitRoutine 루틴 공유'));
  } catch (_) {
    if (context.mounted) _snack(context, '공유 코드를 클립보드에 복사했어요.');
  }
}

/// 친구 루틴 불러오기: 친구가 보낸 루틴 / 친구 루틴에서 고르기 / 코드 붙여넣기.
Future<void> importRoutineSheet(BuildContext context, DateTime date) async {
  final state = context.read<AppState>();
  final friends = state.cloudSignedIn ? state.partners.where((p) => !p.pending).toList() : <PartnerLink>[];
  final received = state.receivedRoutines();
  final pick = await showAppSheet<Object>(
    context: context,
    isScrollControlled: true,
    builder: (c) {
      final text = Theme.of(c).textTheme;
      final cs = Theme.of(c).colorScheme;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('${date.month}/${date.day} 친구 루틴 불러오기', style: text.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('운동·세트·횟수는 그대로, 무게는 내 기준으로 바뀌어요.', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
          if (friends.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text('친구가 보낸 루틴', style: text.labelLarge)),
            FutureBuilder<List<(PartnerLink, ChatMessage, SharedRoutine)>>(
              future: received,
              builder: (c, snap) {
                if (!snap.hasData) {
                  return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()));
                }
                final list = snap.data!.take(15).toList();
                if (list.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                    child: Text('아직 받은 루틴이 없어요.', style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  );
                }
                return Column(children: [
                  for (final (f, m, r) in list)
                    ListTile(
                      leading: const Icon(Icons.mark_email_unread_outlined),
                      title: Text(r.title.isEmpty ? '공유 루틴' : r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${f.display} · ${m.at.month}/${m.at.day} · ${r.items.length}개 운동'),
                      onTap: () => Navigator.pop(c, m.code!),
                    ),
                ]);
              },
            ),
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text('친구 루틴에서 고르기', style: text.labelLarge)),
            for (final f in friends)
              ListTile(
                leading: CircleAvatar(child: Text(f.display.characters.first)),
                title: Text(f.display),
                subtitle: const Text('최근 기록·예정 루틴'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(c, f),
              ),
          ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.content_paste),
            title: const Text('공유 코드 붙여넣기'),
            onTap: () => Navigator.pop(c, 'paste'),
          ),
        ]),
      );
    },
  );
  if (pick == null || !context.mounted) return;
  if (pick is PartnerLink) return _friendPlans(context, pick, date);
  if (pick == 'paste') return _pasteCodeDialog(context, date);
  if (pick is String) return importCode(context, pick, date: date);
}

/// 친구의 최근 기록·예정 루틴 목록에서 하나 골라 불러온다.
Future<void> _friendPlans(BuildContext context, PartnerLink f, DateTime date) async {
  final future = CloudSync.instance.fetchPartner(f.uid);
  final pick = await showAppSheet<PartnerPlan>(
    context: context,
    isScrollControlled: true,
    builder: (c) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
      child: FutureBuilder<PartnerProfile?>(
        future: future,
        builder: (c, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
          }
          final pp = snap.data;
          final plans = pp == null ? <PartnerPlan>[] : [...pp.upcomingPlans, ...pp.finishedPlans].where((p) => p.exercises.isNotEmpty).toList();
          return ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('${f.display}의 루틴', style: Theme.of(c).textTheme.titleMedium),
            ),
            if (plans.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('불러올 루틴이 없어요.')),
            for (final p in plans)
              ListTile(
                leading: Icon(p.finished ? Icons.check_circle : Icons.schedule),
                title: Text(p.title.isEmpty ? p.focus.map((g) => g.label).join('·') : p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${p.date.month}/${p.date.day}${p.finished ? ' 한 운동' : ' 예정'} · ${p.exercises.length}개 운동'),
                onTap: () => Navigator.pop(c, p),
              ),
          ]);
        },
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  await importPartnerPlanUi(context, pick, f.display, date: date);
}

Future<void> _pasteCodeDialog(BuildContext context, DateTime date) async {
  final c = TextEditingController();
  final clip = await Clipboard.getData('text/plain');
  if (clip?.text != null && clip!.text!.contains('FR1:')) c.text = clip.text!;
  if (!context.mounted) return;
  final code = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('공유 코드 붙여넣기'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('친구가 보낸 공유 코드(FR1:…)를 붙여넣으세요.'),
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
  if (decodeRoutine(code) == null) {
    _snack(context, '코드를 읽지 못했어요. 전체를 그대로 붙여넣었는지 확인하세요.');
    return;
  }
  await importCode(context, code, date: date);
}
