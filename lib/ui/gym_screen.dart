import '../services/ocr.dart';
import '../data/label_match.dart';
import 'official_gyms_screen.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/body_model.dart';
import '../data/brands.dart';
import '../data/catalog.dart';
import '../models/models.dart';
import '../services/cloud_sync.dart';
import '../services/partner.dart';
import '../state/app_state.dart';
import 'widgets/custom_move_dialog.dart';
import 'widgets/body_view.dart';
import 'widgets/equipment_look.dart';
import 'widgets/real_photos.dart';
import 'widgets/exercise_sheet.dart';
import 'widgets/app_sheet.dart';
import 'widgets/seg_label.dart';
import 'widgets/profile_button.dart';

/// '기구 수정하기' 모드. 켜야만 기구 빼기(휴지통·밀어서 빼기)가 보인다(실수로 지우지 않게).
final _equipEditing = ValueNotifier(false);

/// 헬스장별 보유 기구 추가/수정/삭제 (요구사항 3) + 기구 3D/특징 보기.
class GymScreen extends StatelessWidget {
  const GymScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final gym = state.activeGym;
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    // 좁은 폰·큰 글자: 앱바 버튼을 아이콘만으로(넘침 방지).
    final narrow = MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 330;
    return Scaffold(
      appBar: AppBar(
        title: gym == null
            ? const Text('헬스장')
            : DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: gym.id,
                  isExpanded: true, // 긴 헬스장 이름은 줄여서(좁은 폰에서 버튼과 겹치지 않게)
                  items: state.gyms
                      .map((g) => DropdownMenuItem(value: g.id, child: Text(g.name, style: text.titleLarge, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => v == null ? null : state.setActiveGym(v),
                ),
              ),
        actions: [
          if (narrow)
            IconButton(tooltip: '공식 찾기', onPressed: () => OfficialGymsScreen.open(context), icon: const Icon(Icons.verified_outlined))
          else
            TextButton.icon(
              onPressed: () => OfficialGymsScreen.open(context),
              icon: const Icon(Icons.verified_outlined, size: 18),
              label: const Text('공식 찾기'),
            ),
          if (gym != null && gym.equipment.isNotEmpty)
            ValueListenableBuilder<bool>(
              valueListenable: _equipEditing,
              builder: (_, editing, _) => editing
                  ? Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: FilledButton.tonal(onPressed: () => _equipEditing.value = false, child: const Text('완료')),
                    )
                  : narrow
                      ? IconButton(tooltip: '기구 수정', onPressed: () => _equipEditing.value = true, icon: const Icon(Icons.edit_outlined))
                      : TextButton.icon(
                      onPressed: () => _equipEditing.value = true,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('기구 수정'),
                    ),
            ),
          PopupMenuButton<String>(
            onSelected: (v) => _gymMenu(context, state, v),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'add', child: Text('헬스장 추가')),
              const PopupMenuItem(value: 'import', child: Text('친구 헬스장 가져오기')),
              if (gym != null && state.isAdmin)
                PopupMenuItem(value: 'publish', child: Text(gym.officialId == null ? '관리자 · 공식 헬스장으로 등록' : '관리자 · 공식 헬스장 갱신')),
              if (gym != null && state.cloudSignedIn) const PopupMenuItem(value: 'resync', child: Text('친구 데이터로 동기화')),
              if (gym != null && state.cloudSignedIn) const PopupMenuItem(value: 'restore', child: Text('백업에서 기구 되살리기')),
              if (gym != null && gym.equipment.isNotEmpty)
                const PopupMenuItem(value: 'editEquip', child: Text('기구 수정하기(빼기)')),
              if (gym != null) const PopupMenuItem(value: 'rename', child: Text('이름 변경')),
              if (gym != null) const PopupMenuItem(value: 'standard', child: Text('대중적인 기본 기구 일괄 추가')),
              if (gym != null) const PopupMenuItem(value: 'delete', child: Text('이 헬스장 삭제')),
            ],
          ),
          const ProfileButton(),
        ],
      ),
      floatingActionButton: gym == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _addEquipment(context, state, gym),
              icon: const Icon(Icons.add),
              label: const Text('기구 추가'),
            ),
      body: gym == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.store_mall_directory_outlined, size: 72, color: cs.primary),
                  const SizedBox(height: 12),
                  Text('등록된 헬스장이 없어요', style: text.titleLarge),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => OfficialGymsScreen.open(context),
                    icon: const Icon(Icons.verified_outlined),
                    label: const Text('공식 헬스장 찾기'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _gymMenu(context, state, 'add'),
                    icon: const Icon(Icons.add),
                    label: const Text('직접 추가'),
                  ),
                ],
              ),
            )
          : gym.equipment.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('보유 기구를 추가하세요', style: text.titleLarge),
                        const SizedBox(height: 8),
                        Text('기구를 등록하면 그 기구로 할 수 있는 운동만 루틴에 들어갑니다.',
                            textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: () => state.addStandardEquipment(gym.id),
                          child: const Text('대중적인 기본 기구 16종 일괄 추가'),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(children: [
                  OfficialGymBanner(gym: gym),
                  Expanded(child: _EquipmentList(gym: gym)),
                ]),
    );
  }

  /// 연결된 친구(내가 가져온 원본 주인, 또는 내 헬스장을 가져간 친구) 데이터로 이 헬스장 기구를 맞춘다.
  /// 바뀐 게 없어도 언제든 누를 수 있다.
  Future<void> _syncFromFriend(BuildContext context, AppState state, Gym gym) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('연결된 친구 헬스장을 확인하는 중…'), duration: Duration(seconds: 2)));
    await state.checkLinkedGyms(force: true);
    if (!context.mounted) return;
    final links = state.gymLinks[gym.id] ?? const <GymUpdate>[];
    if (links.isEmpty) {
      if (gym.isShared) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('${gym.sharedName ?? '친구'} 님 데이터로 동기화할까요?'),
            content: const Text('지금 기구가 친구 헬스장 기구로 바뀌어요. 내 사진은 유지되고, 지금 상태는 백업해 둬요.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('동기화')),
            ],
          ),
        );
        if (ok != true) return;
        final msg = await state.resyncSharedGym(gym);
        messenger.showSnackBar(SnackBar(content: Text(msg)));
      } else {
        messenger.showSnackBar(SnackBar(content: Text('${gym.name}과 연결된 친구 헬스장이 없어요. 친구가 이 헬스장을 가져가거나, 메뉴의 "친구 헬스장 가져오기"로 연결하세요. (친구 앱이 옛 버전이면 안 보여요)')));
      }
      return;
    }
    final GymUpdate? pick = links.length == 1
        ? links.first
        : await showAppSheet<GymUpdate>(
            context: context,
            builder: (c) => SafeArea(
              child: ListView(shrinkWrap: true, children: [
                const ListTile(title: Text('누구 데이터로 맞출까요?')),
                for (final l in links)
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text('${l.friendName} 님 · ${l.remote.name}'),
                    subtitle: Text(l.gym.equipSignature == equipmentSignature(l.remote.equipment) ? '지금과 같음' : '차이: ${l.summary}'),
                    onTap: () => Navigator.pop(c, l),
                  ),
              ]),
            ),
          );
    if (pick == null || !context.mounted) return;
    final same = pick.gym.equipSignature == equipmentSignature(pick.remote.equipment);
    if (same) {
      messenger.showSnackBar(SnackBar(content: Text('${pick.friendName} 님 데이터와 이미 같아요.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${pick.friendName} 님 데이터로 동기화할까요?'),
        content: Text('${pick.summary} · 기구 ${gym.equipment.length}개 → ${pick.remote.equipment.length}개. 내 사진은 유지되고, 지금 상태는 백업해 둬요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('동기화')),
        ],
      ),
    );
    if (ok != true) return;
    await state.acceptGymUpdate(pick);
    messenger.showSnackBar(SnackBar(content: Text('${gym.name} 기구를 ${pick.friendName} 님 데이터로 맞췄어요.')));
  }

  /// 백업 슬롯을 골라 이 헬스장의 기구만 그때 상태로 되돌린다.
  Future<void> _restoreFromBackup(BuildContext context, AppState state, Gym gym) async {
    List<BackupInfo> list;
    try {
      list = await CloudSync.instance.listBackups();
    } catch (_) {
      list = const [];
    }
    if (!context.mounted) return;
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('백업이 없어요.')));
      return;
    }
    final b = await showAppSheet<BackupInfo>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: Text('${gym.name} 기구를 언제 상태로 되돌릴까요?'), subtitle: const Text('이 헬스장 기구만 바뀌고 운동 기록은 그대로예요. 지금 상태도 먼저 백업해요.')),
          for (final x in list)
            ListTile(
              leading: Icon(x.auto ? Icons.history : Icons.save_outlined),
              title: Text(x.label),
              subtitle: Text('${x.at.month}/${x.at.day} ${x.at.hour}:${x.at.minute.toString().padLeft(2, '0')}'),
              onTap: () => Navigator.pop(c, x),
            ),
        ]),
      ),
    );
    if (b == null || !context.mounted) return;
    final eq = await state.gymEquipmentInBackup(b, gym);
    if (!context.mounted) return;
    if (eq == null || eq.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('그 백업에는 ${gym.name} 기구가 없어요. 다른 백업을 골라보세요.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('기구 ${eq.length}개로 되돌릴까요?'),
        content: Text('${eq.take(6).map((e) => e.displayName).join(', ')}${eq.length > 6 ? ' 외 ${eq.length - 6}개' : ''} · 지금 ${gym.equipment.length}개 → ${eq.length}개'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('되돌리기')),
        ],
      ),
    );
    if (ok != true) return;
    await state.restoreGymEquipment(gym, eq);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${gym.name} 기구 ${eq.length}개를 되살렸어요.')));
    }
  }

  Future<void> _gymMenu(BuildContext context, AppState state, String v) async {
    final gym = state.activeGym;
    switch (v) {
      case 'official':
        await OfficialGymsScreen.open(context);
      case 'publish':
        if (gym != null) await publishOfficialDialog(context, gym);
      case 'editEquip':
        _equipEditing.value = true;
      case 'add':
        final name = await _prompt(context, '헬스장 이름', '예: 집 앞 피트니스');
        if (name != null) await state.addGym(name);
      case 'import':
        await _importFriendGym(context, state);
      case 'resync':
        if (gym != null) await _syncFromFriend(context, state, gym);
      case 'restore':
        if (gym != null) await _restoreFromBackup(context, state, gym);
      case 'rename':
        if (gym == null) return;
        final name = await _prompt(context, '헬스장 이름', gym.name, initial: gym.name);
        if (name != null && name.trim().isNotEmpty) await state.renameGym(gym.id, name.trim());
      case 'standard':
        if (gym != null) await state.addStandardEquipment(gym.id);
      case 'delete':
        if (gym == null) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('${gym.name} 삭제'),
            content: const Text('기구 목록이 함께 삭제됩니다.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('삭제')),
            ],
          ),
        );
        if (ok == true) await state.deleteGym(gym.id);
    }
  }

  /// 친구가 등록한 헬스장(기구 데이터 포함)을 내 목록으로 가져온다. 같은 이름이 이미 있으면 합치기/교체/따로.
  Future<void> _importFriendGym(BuildContext context, AppState state) async {
    if (!state.cloudSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('로그인하면 친구 헬스장을 가져올 수 있어요.')));
      return;
    }
    final friends = state.partners.where((p) => !p.pending).toList();
    if (friends.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('친구가 없어요. 홈 상단 친구에서 먼저 추가하세요.')));
      return;
    }
    final friend = await showDialog<PartnerLink>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('누구 헬스장을 가져올까요?'),
        children: [for (final p in friends) SimpleDialogOption(onPressed: () => Navigator.pop(c, p), child: Text(p.display))],
      ),
    );
    if (friend == null || !context.mounted) return;
    PartnerProfile? pp;
    try {
      pp = await CloudSync.instance.fetchPartner(friend.uid);
    } catch (_) {}
    final gyms = pp?.gyms ?? const <PartnerGym>[];
    if (!context.mounted) return;
    if (gyms.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${friend.display} 님의 헬스장 정보가 없어요(새 버전으로 한 번 접속해야 보여요).')));
      return;
    }
    final canon = await CloudSync.instance.listSharedGyms().catchError((_) => <String, Map<String, dynamic>>{});
    if (!context.mounted) return;
    final g = await showDialog<PartnerGym>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('${friend.display} 님의 헬스장'),
        children: [
          for (final g in gyms)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, g),
              child: Row(children: [
                Expanded(child: Text('${g.name} · 기구 ${g.equipment.isEmpty ? g.types.length : g.equipment.length}개')),
                if (canon[Gym.nameKey(g.name)]?['owner'] == friend.uid) const Icon(Icons.verified, size: 18),
              ]),
            ),
        ],
      ),
    );
    if (g == null || !context.mounted) return;
    final same = state.gyms.where((x) => Gym.nameKey(x.name) == Gym.nameKey(g.name)).toList();
    var mode = 'new';
    String? target;
    if (same.isNotEmpty) {
      final c0 = canon[Gym.nameKey(g.name)];
      final hint = c0 == null
          ? '관리자가 대표 데이터를 아직 정하지 않았어요.'
          : (c0['owner'] == friend.uid ? '관리자가 ${friend.display} 님 데이터를 대표로 지정했어요 → 교체를 권해요.' : '관리자가 ${c0['ownerName']} 님 데이터를 대표로 지정했어요.');
      mode = await showDialog<String>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text('"${same.first.name}" 이(가) 이미 있어요'),
              content: Text('같은 이름의 헬스장이 내 목록에 있어요. $hint'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, 'new'), child: const Text('따로 추가')),
                TextButton(onPressed: () => Navigator.pop(c, 'merge'), child: const Text('합치기(내 설정 우선)')),
                FilledButton(onPressed: () => Navigator.pop(c, 'replace'), child: const Text('친구 데이터로 교체')),
              ],
            ),
          ) ??
          '';
      if (mode.isEmpty || !context.mounted) return;
      target = same.first.id;
    }
    final gym = await state.importPartnerGym(friend, g, mode: mode, targetGymId: target);
    await state.setActiveGym(gym.id);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${gym.name} · 기구 ${gym.equipment.length}개. 메뉴의 "다시 동기화"로 언제든 최신 데이터를 받을 수 있어요.')));
    }
  }

  Future<void> _addEquipment(BuildContext context, AppState state, Gym gym) async {
    final result = await showAppSheet<PickerResult>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => _EquipmentPicker(
        have: gym.equipment.map((e) => e.type).toSet(),
        brands: {for (final e in gym.equipment) if (e.brand != null) e.brand!},
        owners: {
          for (final t in {for (final e in gym.equipment) ...e.allTypes})
            t: [for (final e in gym.equipment) if (e.allTypes.contains(t)) e.displayName],
        },
      ),
    );
    if (result == null || !context.mounted) return;
    final custom = result.custom;
    if (custom != null) {
      await state.addEquipment(gym.id, custom.types.first,
          name: custom.name, mechanism: custom.mechanism, extraTypes: custom.types.skip(1).toList(), move: custom.move);
      if (context.mounted) {
        final m = custom.move;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(m != null
                ? '"${custom.name}" 추가 · ${m.group.label} 운동으로 루틴에 넣어요'
                : '"${custom.name}" 추가 · ${custom.types.map((t) => t.label).join(' + ')} 기준으로 운동을 짭니다')));
      }
      return;
    }
    for (final p in result.named) {
      await state.addEquipment(gym.id, p.model.type,
          name: p.model.name,
          mechanism: p.model.mechanism,
          brand: p.brandKey,
          extraTypes: p.model.extra.isEmpty ? null : List.of(p.model.extra),
          weightBasis: p.model.perSide ? 'perSide' : null,
          emptyKg: p.model.emptyKg);
    }
    if (result.named.isNotEmpty && result.add.isEmpty && result.remove.isEmpty && result.more.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('브랜드 기구 ${result.named.length}개를 추가했어요.')));
      }
      return;
    }
    // 보유 해제한 기구 삭제
    for (final t in result.remove) {
      for (final e in gym.equipment.where((e) => e.type == t).toList()) {
        await state.removeEquipment(gym.id, e.id);
      }
    }
    // '한 대 더': 하나씩 이름·무게 설정을 받아 같은 종류로 하나 더 등록한다.
    for (final t in result.more) {
      if (!context.mounted) return;
      final detail = await _EquipmentEditor.show(context, t);
      if (detail == null) continue;
      await state.addEquipment(gym.id, t,
          name: detail.customName, maxWeight: detail.maxWeightKg, note: detail.note,
          mechanism: detail.mechanism, stepKg: detail.stepKg, another: true);
    }
    final chosen = result.add;
    if (chosen.isEmpty) {
      if (result.more.isNotEmpty && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('같은 종류 기구를 ${result.more.length}대 더 등록했어요.')));
      }
      if (result.remove.isNotEmpty && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${result.remove.length}개 기구를 보유 목록에서 뺐어요.')));
      }
      return;
    }
    if (chosen.length == 1 && result.remove.isEmpty) {
      if (!context.mounted) return;
      final detail = await _EquipmentEditor.show(context, chosen.first);
      if (detail == null) return;
      await state.addEquipment(gym.id, chosen.first,
          name: detail.customName, maxWeight: detail.maxWeightKg, note: detail.note,
          mechanism: detail.mechanism, stepKg: detail.stepKg);
      return;
    }
    for (final t in chosen) {
      await state.addEquipment(gym.id, t);
    }
    if (context.mounted) {
      final removed = result.remove.isEmpty ? '' : ', ${result.remove.length}개 제거';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${chosen.length}개 기구를 추가$removed했어요. 길게 눌러 별칭/최대중량을 넣을 수 있어요.')));
    }
  }
}

/// 기구 선택기 결과: 새로 추가할 기구와 보유 해제한 기구.
class PickerResult {
  const PickerResult({required this.add, required this.remove, this.named = const [], this.custom, this.more = const []});
  final List<EquipmentType> add;

  /// 이미 있는 종류를 한 대 더(다른 기구로).
  final List<EquipmentType> more;
  final List<EquipmentType> remove;

  /// 브랜드 탭에서 고른 모델(이름·종류·방식·브랜드 그대로 등록).
  final List<BrandPick> named;

  /// 직접 추가(목록에 없는 기구·복합 머신).
  final CustomEquipment? custom;
}

class BrandPick {
  const BrandPick(this.model, this.brandKey);
  final BrandModel model;
  final String brandKey;
}

class CustomEquipment {
  const CustomEquipment({required this.name, required this.types, required this.mechanism, this.move});
  final String name;

  /// 이 기구로 하는 운동을 직접 등록했으면 그 운동(부위·자극 부위).
  final CustomMove? move;

  /// 첫 번째가 주 종류, 나머지는 복합 머신의 겸용 종류.
  final List<EquipmentType> types;
  final LoadMechanism mechanism;
}

/// 목록에 없는 기구 / 복합(짬뽕) 머신 직접 추가.
Future<CustomEquipment?> customEquipmentDialog(BuildContext context, {String initialName = ''}) {
  final nameCtrl = TextEditingController(text: initialName);
  final picked = <EquipmentType>[];
  var query = '';
  var mech = LoadMechanism.pin;
  var mechTouched = false;
  CustomMove? move;
  // 이름으로 기구 종류 추천: 단어마다 종류 이름·별칭과 맞춰 본다(브랜드 이름 같은 건 안 맞으니 자연히 빠짐).
  List<EquipmentType> suggest(String name) {
    final words = name.split(RegExp(r'[\s/·,()]+')).map(searchFold).where((w) => w.length >= 2).toList();
    final full = searchFold(name);
    final scored = <EquipmentType, int>{};
    for (final i in equipmentCatalog) {
      if (i.type == EquipmentType.bodyweight) continue;
      var sc = 0;
      if (full.contains(searchFold(i.type.label.split('(').first))) sc += 3;
      for (final w in words) {
        if (i.type.matches(w)) sc++;
      }
      if (sc > 0) scored[i.type] = sc;
    }
    final out = scored.keys.toList()..sort((a, b) => scored[b]! - scored[a]!);
    return out.take(4).toList();
  }

  LoadMechanism? guessMech(String name) {
    final n = searchFold(name);
    if (RegExp('플레이트|원판|plate|레버리지|leverage|토쳐|torture|해머|hammer').hasMatch(n)) return LoadMechanism.plate;
    if (RegExp('바벨|barbell|덤벨|dumbbell|벤치|bench|랙|rack').hasMatch(n)) return LoadMechanism.free;
    return null;
  }

  if (initialName.isNotEmpty) mech = guessMech(initialName) ?? mech;
  return showDialog<CustomEquipment>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final list = equipmentCatalog.where((i) => i.type != EquipmentType.bodyweight && i.type.matches(query)).toList();
      final text = Theme.of(c).textTheme;
      return AlertDialog(
        title: const Text('기구 직접 추가'),
        content: SizedBox(
          width: double.maxFinite,
          height: 460,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: '기구 이름 (예: 디랙스 레그 익스텐션/컬)'),
              onChanged: (v) => setState(() {
                if (!mechTouched) mech = guessMech(v) ?? mech;
              }),
            ),
            if (suggest(nameCtrl.text).where((t) => !picked.contains(t)).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('이거예요?', style: text.labelMedium),
                  for (final t in suggest(nameCtrl.text).where((t) => !picked.contains(t)))
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text(t.label),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => picked.add(t)),
                    ),
                ]),
              ),
            const SizedBox(height: 8),
            SegmentedButton<LoadMechanism>(
              segments: const [
                ButtonSegment(value: LoadMechanism.pin, label: SegLabel('핀')),
                ButtonSegment(value: LoadMechanism.plate, label: SegLabel('원판')),
                ButtonSegment(value: LoadMechanism.free, label: SegLabel('프리')),
              ],
              selected: {mech},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() {
                mech = s.first;
                mechTouched = true;
              }),
            ),
            const SizedBox(height: 4),
            // 목록에 맞는 종류가 없거나, 부위·자극 부위를 직접 정하고 싶을 때.
            OutlinedButton.icon(
              icon: Icon(move == null ? Icons.add_task : Icons.edit, size: 18),
              label: Text(move == null
                  ? '운동 직접 등록 (부위·자극 부위 정하기)'
                  : '${move!.name.isEmpty ? '직접 등록' : move!.name} · ${move!.group.label}${move!.emphasis.isEmpty ? '' : ' · ${move!.emphasis.take(2).join('·')}'}'),
              onPressed: () async {
                final r = await customMoveDialog(c, initial: move, defaultName: nameCtrl.text.trim());
                if (r != null) setState(() => move = r.$2 ? null : r.$1);
              },
            ),
            const SizedBox(height: 4),
            Text(move == null ? '이 기구로 할 수 있는 운동 종류 (여러 개 = 복합 머신)' : '비슷한 기본 운동도 하려면 종류 선택 (안 골라도 됨)', style: text.labelLarge),
            if (picked.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final t in picked)
                    InputChip(label: Text(t.label), onDeleted: () => setState(() => picked.remove(t)), visualDensity: VisualDensity.compact),
                ]),
              ),
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '예: 레그 컬, 로우, 프레스', isDense: true),
              onChanged: (v) => setState(() => query = v),
            ),
            Expanded(
              child: ListView(children: [
                for (final i in list)
                  CheckboxListTile(
                    dense: true,
                    value: picked.contains(i.type),
                    title: Text(i.type.label),
                    subtitle: Text(i.strengths.take(2).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
                    onChanged: (_) => setState(() => picked.contains(i.type) ? picked.remove(i.type) : picked.add(i.type)),
                  ),
              ]),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
          FilledButton(
            onPressed: nameCtrl.text.trim().isEmpty && picked.isEmpty
                ? null
                : () {
                    if (picked.isEmpty && move == null) {
                      ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('운동 종류를 하나 이상 고르거나, 운동을 직접 등록해 주세요.')));
                      return;
                    }
                    final name = nameCtrl.text.trim().isNotEmpty
                        ? nameCtrl.text.trim()
                        : picked.isNotEmpty
                            ? picked.map((t) => t.label).join(' + ')
                            : (move!.name.isEmpty ? '${move!.group.label} 머신' : move!.name);
                    Navigator.pop(c, CustomEquipment(name: name, types: picked.isEmpty ? [EquipmentType.otherMachine] : List.of(picked), mechanism: mech, move: move));
                  },
            child: const Text('추가'),
          ),
        ],
      );
    }),
  );
}

/// 기구 종류별로 할 수 있는 운동 이름(검색용).
final Map<EquipmentType, List<String>> _exerciseNamesByType = () {
  final m = <EquipmentType, List<String>>{};
  for (final t in EquipmentType.values) {
    m[t] = [for (final ex in exercisesForTypes({t, ...?impliedEquipment[t]})) ex.name];
  }
  return m;
}();

/// 카탈로그 전체(80여 종)에서 검색·분류로 골라 여러 개를 한 번에 추가하는 선택기.
class _EquipmentPicker extends StatefulWidget {
  const _EquipmentPicker({required this.have, this.owners = const {}, this.brands = const {}});
  final Set<EquipmentType> have;

  /// 이 헬스장 기구의 브랜드(이름표 사진 후보 순서용).
  final Set<String> brands;

  /// 기구 종류 → 그 종류로 등록된(또는 그 기능을 포함한) 실제 기구 이름들.
  final Map<EquipmentType, List<String>> owners;

  @override
  State<_EquipmentPicker> createState() => _EquipmentPickerState();
}

class _EquipmentPickerState extends State<_EquipmentPicker> {
  String _query = '';
  EquipmentCategory? _category;
  final _selected = <EquipmentType>{};
  final _removed = <EquipmentType>{};
  /// 이미 있는 종류를 한 대 더(다른 기구로) 추가.
  final _more = <EquipmentType>{};

  /// 브랜드 탭
  bool _byBrand = false;
  final _brandPicked = <BrandModel, String>{};

  /// 기구에 붙은 이름표(브랜드·모델명)를 찍으면 글자를 읽어 브랜드 모델 후보를 보여 준다.
  Future<void> _scanLabel() async {
    final src = await showDialog<ImageSource>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('기구 이름표 사진'), children: [
        SimpleDialogOption(
            onPressed: () => Navigator.pop(c, ImageSource.camera),
            child: const ListTile(leading: Icon(Icons.photo_camera), title: Text('찍기'), contentPadding: EdgeInsets.zero)),
        SimpleDialogOption(
            onPressed: () => Navigator.pop(c, ImageSource.gallery),
            child: const ListTile(leading: Icon(Icons.photo_library), title: Text('앨범에서 고르기'), contentPadding: EdgeInsets.zero)),
      ]),
    );
    if (src == null || !mounted) return;
    final x = await ImagePicker().pickImage(source: src, maxWidth: 2000, maxHeight: 2000, imageQuality: 90);
    if (x == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('이름표 글자 읽는 중… (처음엔 30초쯤 걸릴 수 있어요)'), duration: Duration(seconds: 60)));
    String? read;
    try {
      read = await recognizeText(await x.readAsBytes());
    } catch (_) {
      read = null;
    }
    messenger.hideCurrentSnackBar();
    if (!mounted) return;
    if (read == null) {
      messenger.showSnackBar(const SnackBar(content: Text('이 기기에선 글자를 읽을 수 없어요. 검색이나 직접 추가를 써 주세요.')));
      return;
    }
    final text = read.trim();
    final found = matchLabel(text, prefer: widget.brands);
    final firstLine = text.split('\n').map((l) => l.trim()).firstWhere((l) => l.length >= 2, orElse: () => '');
    final pick = await showDialog<Object>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(found.isEmpty ? '맞는 모델을 못 찾았어요' : '이 기구인가요?'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            for (final m in found)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: BrandBadge(brand: m.brand),
                title: Text(m.model.name),
                subtitle: Text('${m.brand.name} · ${m.model.type.label}'),
                onTap: () => Navigator.pop(c, m),
              ),
            const Divider(),
            Text('읽은 글자: ${text.isEmpty ? '(없음)' : text.replaceAll('\n', ' / ')}',
                style: Theme.of(c).textTheme.bodySmall, maxLines: 4, overflow: TextOverflow.ellipsis),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(c, 'custom'), child: const Text('직접 추가')),
        ],
      ),
    );
    if (!mounted || pick == null) return;
    if (pick is LabelMatch) {
      Navigator.pop(context, PickerResult(add: const [], remove: const [], named: [BrandPick(pick.model, pick.brand.key)]));
      return;
    }
    final custom = await customEquipmentDialog(context, initialName: firstLine);
    if (custom != null && mounted) {
      Navigator.pop(context, PickerResult(add: const [], remove: const [], custom: custom));
    }
  }

  Future<void> _custom() async {
    final custom = await customEquipmentDialog(context, initialName: _query.trim());
    if (custom != null && mounted) {
      Navigator.pop(context, PickerResult(add: const [], remove: const [], custom: custom));
    }
  }

  Widget _brandList(ScrollController ctrl, ColorScheme cs, TextTheme text) {
    final q = _query.trim().toLowerCase();
    final tokens = q.split(RegExp(r'\s+')).map(searchFold).where((t) => t.isNotEmpty).toList();
    // 여러 단어 검색: 단어마다 브랜드 이름/별칭 또는 모델 이름/종류 중 어딘가에 있으면 통과.
    bool hit(EquipmentBrand b, BrandModel m) => tokens.every((t) => b.matches(t) || searchFold(m.name).contains(t) || m.type.matches(t));
    final brands = equipmentBrands.where((b) => q.isEmpty || b.models.any((m) => hit(b, m))).toList();
    return ListView(
      controller: ctrl,
      children: [
        for (final b in brands)
          ExpansionTile(
            key: ValueKey('${b.key}-${q.isNotEmpty}'),
            initiallyExpanded: q.isNotEmpty,
            leading: BrandBadge(brand: b),
            title: Text(b.name),
            subtitle: Text(b.note.isEmpty ? '${b.models.length}개 모델' : '${b.models.length}개 모델 · ${b.note}', maxLines: 2, overflow: TextOverflow.ellipsis),
            children: [
              for (final m in b.models.where((m) => q.isEmpty || hit(b, m)))
                CheckboxListTile(
                  dense: true,
                  value: _brandPicked.containsKey(m),
                  secondary: GestureDetector(
                    onTap: () => showEquipmentPreview(context, m.type, title: m.name),
                    child: EquipmentPhoto(type: m.type, size: 44),
                  ),
                  title: Text(m.name),
                  subtitle: Text('${m.type.label} · ${m.mechanism.label}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  onChanged: (_) => setState(() => _brandPicked.containsKey(m) ? _brandPicked.remove(m) : _brandPicked[m] = b.key),
                ),
            ],
          ),
        ListTile(
          leading: Icon(Icons.add_circle_outline, color: cs.tertiary),
          title: const Text('찾는 모델이 없나요? 직접 추가'),
          subtitle: const Text('이름을 그대로 쓰고, 복합 머신이면 되는 운동 종류를 여러 개 고르세요.'),
          onTap: _custom,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final items = equipmentCatalog
        .where((i) => i.type != EquipmentType.bodyweight)
        .where((i) => _category == null || i.type.category == _category)
        .where((i) =>
            i.type.matches(_query) ||
            i.strengths.any((s) => s.toLowerCase().contains(_query.toLowerCase())) ||
            (_exerciseNamesByType[i.type] ?? const []).any((n) => n.toLowerCase().contains(_query.toLowerCase())))
        .toList();
    final q = _query.trim();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.95,
      builder: (c, ctrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                Expanded(child: Text('기구 선택', style: text.titleMedium)),
                Text('${equipmentCatalog.length - 1}종 · 이미 ${widget.have.length}개 보유',
                    style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(children: [
              Expanded(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: SegLabel('종류별'), icon: Icon(Icons.category_outlined)),
                    ButtonSegment(value: true, label: SegLabel('브랜드별'), icon: Icon(Icons.storefront_outlined)),
                  ],
                  selected: {_byBrand},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _byBrand = s.first),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(onPressed: _scanLabel, icon: const Icon(Icons.photo_camera_outlined), tooltip: '이름표 사진으로 찾기'),
              const SizedBox(width: 4),
              OutlinedButton.icon(onPressed: _custom, icon: const Icon(Icons.add), label: const Text('직접 추가')),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: InputDecoration(
                hintText: _byBrand ? '검색: 디랙스, 해머, 레그 컬 …' : '검색: 해머, 레그프레스, cable, 둔근 …',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _query.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() => _query = '')),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          if (!_byBrand)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: const Text('전체'), selected: _category == null, onSelected: (_) => setState(() => _category = null)),
                ),
                for (final cat in EquipmentCategory.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(cat.label),
                      selected: _category == cat,
                      onSelected: (_) => setState(() => _category = _category == cat ? null : cat),
                    ),
                  ),
              ],
            ),
          ),
          if (_byBrand) const SizedBox(height: 6),
          if (_byBrand)
            Expanded(child: _brandList(ctrl, cs, text))
          else
          Expanded(
            child: ListView.builder(
              controller: ctrl,
              itemCount: items.length + (q.isEmpty ? 0 : 1),
              itemBuilder: (c, i) {
                if (i == items.length) {
                  return ListTile(
                    leading: Icon(Icons.add_circle_outline, color: cs.tertiary),
                    title: Text('"$q" 이름 그대로 추가'),
                    subtitle: Text(items.isEmpty ? '목록에 없는 기구예요. 비슷한 기구를 골라주면 그 기준으로 운동을 짭니다.' : '위에 없으면 비슷한 기구를 골라 직접 추가'),
                    onTap: () async {
                      final custom = await customEquipmentDialog(context, initialName: q);
                      if (custom != null && context.mounted) {
                        Navigator.pop(context, PickerResult(add: const [], remove: const [], custom: custom));
                      }
                    },
                  );
                }
                final info = items[i];
                final has = widget.have.contains(info.type);
                final rem = _removed.contains(info.type);
                final sel = has ? !rem : _selected.contains(info.type);
                return CheckboxListTile(
                  value: sel,
                  onChanged: (_) => setState(() {
                    if (has) {
                      rem ? _removed.remove(info.type) : _removed.add(info.type);
                    } else {
                      sel ? _selected.remove(info.type) : _selected.add(info.type);
                    }
                  }),
                  secondary: GestureDetector(
                    onTap: () => showEquipmentPreview(context, info.type),
                    child: SizedBox(
                    width: 52,
                    height: 52,
                    child: Stack(children: [
                      EquipmentPhoto(type: info.type, size: 52),
                      if (has)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Container(
                            decoration: BoxDecoration(color: cs.surface, shape: BoxShape.circle),
                            child: Icon(rem ? Icons.remove_circle : Icons.check_circle, size: 18, color: rem ? cs.error : cs.primary),
                          ),
                        ),
                    ]),
                  ),
                  ),
                  title: Text(info.type.label,
                      style: rem ? TextStyle(decoration: TextDecoration.lineThrough, color: cs.onSurfaceVariant) : null),
                  subtitle: Row(children: [
                    Expanded(child: Text(
                    has
                        ? (rem ? '체크 해제됨 · 적용하면 보유 목록에서 빠져요' : '보유: ${(widget.owners[info.type] ?? const []).join(', ')} · 체크를 풀면 제거')
                        : (widget.owners[info.type]?.isNotEmpty ?? false)
                            ? '${widget.owners[info.type]!.join(', ')}에 포함된 기능'
                            : info.strengths.take(3).join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )),
                    if (has && !rem)
                      TextButton.icon(
                        onPressed: () => setState(() => _more.contains(info.type) ? _more.remove(info.type) : _more.add(info.type)),
                        icon: Icon(_more.contains(info.type) ? Icons.check : Icons.add, size: 16),
                        label: Text(_more.contains(info.type) ? '한 대 더 ✓' : '한 대 더'),
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      ),
                  ]),
                  dense: true,
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _selected.isEmpty && _more.isEmpty && _removed.isEmpty && _brandPicked.isEmpty
                        ? (_byBrand ? '브랜드 모델을 체크해서 추가' : '체크해서 추가 · 보유 기구는 체크를 풀어 제거')
                        : [
                            if (_selected.isNotEmpty || _more.isNotEmpty) '${_selected.length + _more.length}개 추가',
                            if (_brandPicked.isNotEmpty) '브랜드 ${_brandPicked.length}개',
                            if (_removed.isNotEmpty) '${_removed.length}개 제거',
                          ].join(' · '),
                    style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _selected.isEmpty && _more.isEmpty && _removed.isEmpty && _brandPicked.isEmpty
                      ? null
                      : () => Navigator.pop(
                          context,
                          PickerResult(
                            add: _selected.toList(),
                            more: _more.toList(),
                            remove: _removed.toList(),
                            named: [for (final e in _brandPicked.entries) BrandPick(e.key, e.value)],
                          ),
                        ),
                  icon: Icon(_selected.isEmpty && _more.isEmpty && _brandPicked.isEmpty && _removed.isNotEmpty ? Icons.check : Icons.add),
                  label: Text(_selected.isEmpty && _more.isEmpty && _brandPicked.isEmpty && _removed.isNotEmpty ? '적용' : '추가'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> _prompt(BuildContext context, String title, String hint, {String? initial}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('확인')),
      ],
    ),
  );
}

class _EquipmentList extends StatefulWidget {
  const _EquipmentList({required this.gym});
  final Gym gym;

  @override
  State<_EquipmentList> createState() => _EquipmentListState();
}

class _EquipmentListState extends State<_EquipmentList> {
  bool get _editing => _equipEditing.value;
  Gym get gym => widget.gym;

  void _changed() => setState(() {});

  @override
  void initState() {
    super.initState();
    _equipEditing.addListener(_changed);
  }

  @override
  void dispose() {
    _equipEditing.removeListener(_changed);
    _equipEditing.value = false; // 화면을 떠나면 수정 모드 끔
    super.dispose();
  }

  /// 기구 빼기. 바로 지우고, 잘못 눌렀으면 '되돌리기'로 원래 자리에 복구.
  Future<void> _remove(BuildContext context, AppState state, GymEquipment e) async {
    final index = gym.equipment.indexOf(e);
    final messenger = ScaffoldMessenger.of(context);
    await state.removeEquipment(gym.id, e.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${e.displayName} 뺐어요'),
        // 되돌리기 버튼이 있어도 5초 뒤엔 사라지게(기본값은 계속 떠 있음)
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(label: '되돌리기', onPressed: () => state.restoreEquipment(gym.id, e, index)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    // 부위별로 묶어서 보여준다.
    final byGroup = <MuscleGroup, List<GymEquipment>>{};
    for (final e in gym.equipment) {
      final groups = equipmentInfo(e.type).groups;
      final g = e.move?.group ?? (groups.isEmpty ? MuscleGroup.cardio : groups.first);
      byGroup.putIfAbsent(g, () => []).add(e);
    }
    final order = [
      MuscleGroup.chest, MuscleGroup.back, MuscleGroup.legs, MuscleGroup.shoulder,
      MuscleGroup.arms, MuscleGroup.abs, MuscleGroup.cardio,
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 90),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
              _editing
                  ? '${gym.equipment.length}개 기구 · 🗑를 누르거나 왼쪽으로 밀면 빠져요 · 다 하면 위 ‘완료’'
                  : '${gym.equipment.length}개 기구 · 탭하면 3D·특징·수정 · 빼려면 위 ‘기구 수정’',
              style: text.bodySmall?.copyWith(color: _editing ? cs.error : cs.onSurfaceVariant)),
        ),
        for (final g in order)
          if (byGroup[g] != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(g.label, style: text.labelLarge?.copyWith(color: cs.primary)),
            ),
            for (final e in byGroup[g]!)
              Dismissible(
                key: ValueKey(e.id),
                direction: _editing ? DismissDirection.endToStart : DismissDirection.none,
                background: Container(
                  color: cs.errorContainer,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  child: Icon(Icons.delete, color: cs.onErrorContainer),
                ),
                onDismissed: (_) => _remove(context, state, e),
                child: ListTile(
                  leading: EquipmentThumb(eq: e),
                  title: Text(e.displayName),
                  subtitle: Text(
                    [
                      if (e.customName != null && e.customName!.isNotEmpty) e.type.label,
                      equipmentInfo(e.type).strengths.take(2).join(' · '),
                      if (e.mechanism != LoadMechanism.none) '${e.mechanism.label.split(' ').first} ${e.effectiveStepFor(state.currentUser?.sex ?? Sex.male)}kg',
                      if (e.maxWeightKg != null) '최대 ${e.maxWeightKg!.toInt()}kg',
                      if (e.sledMatters && e.emptyKg != null) '빈 기구 ${e.emptyKg!.toInt()}kg',
                      if (e.sledMatters && e.effectivePlateBasis == 'full') '기구 포함 기준',
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _editing
                      ? IconButton(
                          icon: Icon(Icons.delete_outline, color: cs.error),
                          tooltip: '이 기구 빼기',
                          onPressed: () => _remove(context, state, e),
                        )
                      : null,
                  onTap: () => _EquipmentDetail.show(context, e, gym.id),
                  onLongPress: () async {
                    final edited = await _EquipmentEditor.show(context, e.type, existing: e);
                    if (edited != null) await state.updateEquipment(gym.id, edited);
                  },
                ),
              ),
          ],
      ],
    );
  }
}

class _EquipmentDetail extends StatelessWidget {
  const _EquipmentDetail({required this.eq, required this.gymId});
  final GymEquipment eq;
  final String gymId;

  static Future<void> show(BuildContext context, GymEquipment eq, String gymId) => showAppSheet(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _EquipmentDetail(eq: eq, gymId: gymId),
      );

  /// 상세 시트를 닫고 수정 창을 연다. 저장하면 상세 시트를 새 값으로 다시 띄운다.
  Future<void> _edit(BuildContext context) async {
    final state = context.read<AppState>();
    final nav = Navigator.of(context);
    final outer = nav.context;
    nav.pop();
    final edited = await _EquipmentEditor.show(outer, eq.type, existing: eq);
    if (edited == null) return;
    await state.updateEquipment(gymId, edited);
    if (outer.mounted) await show(outer, edited, gymId);
  }

  @override
  Widget build(BuildContext context) {
    final info = equipmentInfo(eq.type);
    final text = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final exercises = exercisesForTypes(eq.coveredTypes);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (c, ctrl) => ListView(
        controller: ctrl,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Text(eq.displayName, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          if (eq.displayName != eq.type.label)
            Text(eq.type.label, style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.edit, size: 18),
              label: Text(eq.type == EquipmentType.multiStation ? '수정 · 달린 스테이션 고르기' : '수정 (이름·무게·메모·다른 운동)'),
              onPressed: () => _edit(context),
            ),
          ),
          if (eq.type == EquipmentType.multiStation)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                eq.extraTypes.isEmpty
                    ? '달린 스테이션: 기본 구성(케이블·랫풀다운·로우·체스트 프레스·펙덱·레그 익스텐션·레그 컬)'
                    : '달린 스테이션: ${eq.extraTypes.map((t) => t.label).join(' · ')}',
                style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              icon: Icon(eq.move == null ? Icons.add_task : Icons.edit, size: 18),
              label: Text(eq.move == null
                  ? '운동 직접 등록 (부위·자극 부위 정하기)'
                  : '직접 등록한 운동: ${customExercise(eq).name} · ${eq.move!.group.label}'),
              onPressed: () async {
                final state = context.read<AppState>();
                final nav = Navigator.of(context);
                final outer = nav.context;
                final r = await customMoveDialog(context, initial: eq.move, defaultName: eq.displayName);
                if (r == null) return;
                await state.setEquipmentMove(gymId, eq.id, r.$2 ? null : r.$1);
                nav.pop();
                if (outer.mounted) await show(outer, eq, gymId);
              },
            ),
          ),
          const SizedBox(height: 12),
          EquipmentLookSection(gymId: gymId, equipmentId: eq.id),
          const SizedBox(height: 12),
          Text(info.summary, style: text.bodyLarge),
          const SizedBox(height: 8),
          Text('이 기구가 잘 먹는 포인트', style: text.titleSmall),
          ...info.strengths.map((s) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.bolt, color: cs.primary, size: 20),
                title: Text(s),
              )),
          if (eq.note != null && eq.note!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('메모', style: text.titleSmall),
            Text(eq.note!),
          ],
          const SizedBox(height: 12),
          Text('이 기구로 자극하는 부위', style: text.titleSmall),
          const SizedBox(height: 8),
          BodyMuscleView(map: musclesForEquipment(eq.type), height: 240),
          const SizedBox(height: 16),
          Text('이 기구로 하는 운동 ${exercises.length}개 · 눌러서 방법 보기', style: text.titleSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: exercises
                .map((x) => ActionChip(
                      label: Text(x.name),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => ExerciseSheet.show(context, x, eq.type),
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _EquipmentEditor extends StatefulWidget {
  const _EquipmentEditor({required this.type, this.existing});
  final EquipmentType type;
  final GymEquipment? existing;

  static Future<GymEquipment?> show(BuildContext context, EquipmentType type, {GymEquipment? existing}) =>
      showDialog<GymEquipment>(
        context: context,
        builder: (_) => _EquipmentEditor(type: type, existing: existing),
      );

  @override
  State<_EquipmentEditor> createState() => _EquipmentEditorState();
}

class _EquipmentEditorState extends State<_EquipmentEditor> {
  late final TextEditingController _name;
  late final TextEditingController _max;
  late final TextEditingController _note;
  late final TextEditingController _step;
  late final TextEditingController _empty;
  late LoadMechanism _mech;
  String? _basis;
  String? _plateBasis;
  late bool _dual;
  late List<EquipmentType> _extra;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.customName ?? '');
    _max = TextEditingController(text: widget.existing?.maxWeightKg?.toInt().toString() ?? '');
    _note = TextEditingController(text: widget.existing?.note ?? '');
    _mech = widget.existing?.mechanism ?? LoadMechanism.defaultFor(widget.type);
    _basis = widget.existing?.weightBasis;
    _plateBasis = widget.existing?.plateBasis;
    _empty = TextEditingController(text: widget.existing?.emptyKg == null ? '' : _fmt(widget.existing!.emptyKg!));
    _dual = widget.existing?.dualStack ?? false;
    _extra = List.of(widget.existing?.extraTypes ?? const <EquipmentType>[]);
    _step = TextEditingController(text: widget.existing?.stepKg == null ? '' : _fmt(widget.existing!.stepKg!));
  }

  String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  @override
  void dispose() {
    _name.dispose();
    _max.dispose();
    _note.dispose();
    _step.dispose();
    _empty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMachine = ![
      EquipmentType.barbell, EquipmentType.dumbbell, EquipmentType.flatBench, EquipmentType.inclineBench,
      EquipmentType.pullUpBar, EquipmentType.dipStation, EquipmentType.romanChair, EquipmentType.kettlebell,
      EquipmentType.treadmill, EquipmentType.bike, EquipmentType.rower, EquipmentType.stairClimber,
      EquipmentType.elliptical, EquipmentType.bodyweight,
    ].contains(widget.type);
    final multi = widget.type == EquipmentType.multiStation;
    return AlertDialog(
      title: Text(widget.existing == null ? '${widget.type.label} 추가' : '${widget.type.label} 수정'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: '별칭 (선택)', hintText: '예: 해머 체스트프레스'),
          ),
          if (multi) ...[
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerLeft, child: Text('달린 스테이션 (케이블 개수·구성은 헬스장마다 달라요)', style: Theme.of(context).textTheme.labelLarge)),
            const SizedBox(height: 2),
            Align(alignment: Alignment.centerLeft, child: Text(
              _extra.isEmpty ? '안 고르면 기본 구성(케이블·랫풀다운·로우·체스트 프레스·펙덱·레그 익스텐션·레그 컬)으로 봐요. 실제로 달린 것만 고르세요.' : '고른 스테이션으로 하는 운동만 루틴에 나와요.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            )),
            const SizedBox(height: 4),
            Wrap(alignment: WrapAlignment.start, spacing: 6, runSpacing: 4, children: [
              for (final t in multiStationOptions)
                FilterChip(
                  label: Text(t.label),
                  selected: _extra.contains(t),
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) => setState(() => v ? _extra.add(t) : _extra.remove(t)),
                ),
            ]),
          ],
          if (isMachine) ...[
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerLeft, child: Text('중량 방식', style: Theme.of(context).textTheme.labelLarge)),
            const SizedBox(height: 4),
            SegmentedButton<LoadMechanism>(
              segments: const [
                ButtonSegment(value: LoadMechanism.pin, label: SegLabel('핀'), icon: Icon(Icons.push_pin_outlined)),
                ButtonSegment(value: LoadMechanism.plate, label: SegLabel('원판'), icon: Icon(Icons.album_outlined)),
                ButtonSegment(value: LoadMechanism.free, label: SegLabel('프리')),
              ],
              selected: {_mech == LoadMechanism.none ? LoadMechanism.pin : _mech},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _mech = v.first),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _step,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: '무게 한 칸 kg',
                    hintText: '기본 ${_fmt((GymEquipment(id: '_', type: widget.type, mechanism: _mech, weightBasis: _basis, dualStack: _dual)).effectiveStepFor(context.read<AppState>().currentUser?.sex ?? Sex.male))}',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _max,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '최대 kg (선택)'),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _mech == LoadMechanism.pin
                    ? '핀 머신: 스택 한 칸 무게(보통 5kg, 수입 머신은 4.5kg)로 처방 무게가 떨어집니다.'
                    : _mech == LoadMechanism.plate
                        ? '원판 머신: 끼우는 원판 단위(보통 2.5kg)로 처방됩니다.'
                        : '프리웨이트: 2.5kg 단위.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
            if (_mech == LoadMechanism.plate) ...[
              const SizedBox(height: 10),
              Align(alignment: Alignment.centerLeft, child: Text('원판 머신 무게 기준', style: Theme.of(context).textTheme.labelLarge)),
              const SizedBox(height: 4),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'plates', label: SegLabel('끼운 원판만')),
                  ButtonSegment(value: 'full', label: SegLabel('빈 기구 포함')),
                ],
                selected: {_plateBasis ?? 'plates'},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _plateBasis = v.first),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _empty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '빈 기구(슬레드·암) 무게 kg (선택)', hintText: '모르면 비워 두세요'),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '레그 프레스·핵 스쿼트 같은 원판 머신은 빈 슬레드 무게가 브랜드마다 달라요. 모르면 "끼운 원판만" 기준으로 두고, 알면 넣어 두면 카드에 기구 포함 무게도 같이 보여요. 공식 값이 알려진 브랜드 모델은 자동으로 채워요.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ],
          if (!multi) ...[
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: Text('무게 표시 기준', style: Theme.of(context).textTheme.labelLarge)),
          const SizedBox(height: 4),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'total', label: SegLabel('양쪽 합계')),
              ButtonSegment(value: 'perSide', label: SegLabel('한쪽 기준')),
            ],
            selected: {_basis ?? (GymEquipment.perSideByDefault(widget.type) || _dual ? 'perSide' : 'total')},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _basis = v.first),
          ),
          Text(
            GymEquipment.perSideByDefault(widget.type)
                ? '덤벨은 보통 한 손 무게로 봐요. 양손 합으로 보고 싶으면 바꾸세요.'
                : '좌우에 원판을 따로 거는 머신(해머 등)은 한쪽 기준이 편해요.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          ],
          if (isMachine && !multi)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _dual,
              title: const Text('좌우 따로 움직임 (핀·스택 2개)'),
              subtitle: const Text("양쪽에 핀을 따로 꽂는 머신. 무게·한 칸·최대 무게를 한쪽 기준으로 보고, 운동마다 '한쪽씩 하기'를 고를 수 있어요."),
              onChanged: (v) => setState(() {
                _dual = v;
                if (v) _basis = 'perSide';
              }),
            ),
          const SizedBox(height: 10),
          if (!multi) ...[
          Align(alignment: Alignment.centerLeft, child: Text('이 기구로 하는 다른 운동(다기능 머신)', style: Theme.of(context).textTheme.labelLarge)),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final t in _extra)
              InputChip(label: Text(t.label), onDeleted: () => setState(() => _extra.remove(t)), visualDensity: VisualDensity.compact),
            ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: const Text('추가'),
              onPressed: () async {
                final t = await _pickExtraType(context, {widget.type, ..._extra});
                if (t != null) setState(() => _extra.add(t));
              },
            ),
          ]),
          ],
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: '메모 (선택)', hintText: '예: 2층 창가, 시트 높이 4'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            GymEquipment(
              id: widget.existing?.id ?? 'new',
              type: widget.type,
              customName: _name.text.trim().isEmpty ? null : _name.text.trim(),
              maxWeightKg: double.tryParse(_max.text),
              note: _note.text.trim().isEmpty ? null : _note.text.trim(),
              mechanism: isMachine ? _mech : LoadMechanism.defaultFor(widget.type),
              stepKg: double.tryParse(_step.text),
              // 수정해도 브랜드·색·사진 정보는 그대로 둔다.
              extraTypes: List.of(_extra),
              brand: widget.existing?.brand,
              frameColor: widget.existing?.frameColor,
              padColor: widget.existing?.padColor,
              shroud: widget.existing?.shroud,
              hasPhoto: widget.existing?.hasPhoto ?? false,
              photoBy: widget.existing?.photoBy,
              weightBasis: multi ? null : _basis,
              dualStack: !multi && _dual,
              plateBasis: isMachine && _mech == LoadMechanism.plate ? _plateBasis : null,
              emptyKg: isMachine && _mech == LoadMechanism.plate ? double.tryParse(_empty.text) : null,
            )..move = widget.existing?.move,
          ),
          child: const Text('저장'),
        ),
      ],
    );
  }
}


/// 다기능 머신에 더할 운동 종류 고르기.
Future<EquipmentType?> _pickExtraType(BuildContext context, Set<EquipmentType> exclude) {
  var query = '';
  return showDialog<EquipmentType>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, setState) {
      final list = equipmentCatalog.where((i) => !exclude.contains(i.type) && i.type != EquipmentType.bodyweight && i.type.matches(query)).toList();
      return AlertDialog(
        title: const Text('어떤 운동도 되나요?'),
        content: SizedBox(
          width: double.maxFinite,
          height: 380,
          child: Column(children: [
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: '예: 슈러그, 로우, 카프'),
              onChanged: (v) => setState(() => query = v),
            ),
            Expanded(
              child: ListView(children: [
                for (final i in list)
                  ListTile(dense: true, title: Text(i.type.label), onTap: () => Navigator.pop(c, i.type)),
              ]),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('취소'))],
      );
    }),
  );
}
