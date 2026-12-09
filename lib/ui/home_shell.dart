import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/catalog.dart';
import '../services/partner.dart';
import '../state/app_state.dart';
import 'calendar_screen.dart';
import 'gym_screen.dart';
import 'home_screen.dart';
import 'stats_screen.dart';
import 'today_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  // 하단 탭: 오늘 · 달력 · 홈(가운데) · 기록 · 헬스장. 내 정보는 각 화면 오른쪽 위 버튼.
  static const _today = 0, _home = 2;
  int _index = _home; // 홈이 첫 화면
  Timer? _inboxTimer;
  bool _askingSwap = false;

  /// 함께 하는 사람이 운동 바꾸기를 제안하면 어느 화면에 있든 바로 묻는다.
  Future<void> _askSwap() async {
    if (_askingSwap || !mounted) return;
    final state = context.read<AppState>();
    if (state.swapProposals.isEmpty) return;
    _askingSwap = true;
    final InboxItem item = state.swapProposals.first;
    final a = exerciseById(item.fromEx ?? '')?.name ?? '운동';
    final b = exerciseById(item.toEx ?? '')?.name ?? '새 운동';
    final d = item.date;
    final accept = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.swap_horiz),
        title: Text('${item.fromName} 님의 운동 바꾸기 제안'),
        content: Text('${d == null ? '' : '${d.month}/${d.day} '}같이 하는 루틴에서\n‘$a’ → ‘$b’(으)로 바꾸자고 해요.\n\n거절하면 나는 $a 그대로 해요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('거절 (나는 그대로)')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('수락')),
        ],
      ),
    );
    if (accept != null) {
      final msg = await state.answerSwap(item, accept: accept);
      if (mounted && msg.isNotEmpty) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
    _askingSwap = false;
    if (mounted && state.swapProposals.isNotEmpty) _askSwap();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 운동 중에 다른 앱을 쓰다 오면 폰이 앱을 닫았다 다시 켤 수 있다. 그때도 홈 말고 오늘(루틴)로.
    final p = context.read<AppState>().todayPlan;
    if (p != null && p.isStarted && !p.isFinished) _index = _today;
    // 파트너 요청/루틴 제안은 앱을 열 때, 돌아올 때, 그리고 2분마다 확인한다.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    _inboxTimer = Timer.periodic(const Duration(minutes: 2), (_) => _refresh());
  }

  void _refresh() {
    if (!mounted) return;
    final state = context.read<AppState>();
    state.resumeSync().whenComplete(() {
      state.catchUpMissed();
      state.refreshInbox();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _inboxTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _go(int i) {
    setState(() => _index = i);
    if (i == _home || i == _today) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const TodayScreen(),
      const CalendarScreen(),
      HomeScreen(onGoToTab: _go),
      const StatsScreen(),
      const GymScreen(),
    ];
    // 홈 탭 배지: 파트너 요청·루틴 제안 + 안 읽은 채팅
    final inboxCount = context.select<AppState, int>((s) => s.inbox.length + s.unreadTotal);
    final swaps = context.select<AppState, int>((s) => s.swapProposals.length);
    if (swaps > 0 && !_askingSwap) WidgetsBinding.instance.addPostFrameCallback((_) => _askSwap());
    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        // 홈은 자체 동그라미 버튼이라 선택 표시(알약)를 겹쳐 그리지 않는다.
        indicatorColor: _index == _home ? Colors.transparent : null,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: _go,
        destinations: [
          const NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: '오늘'),
          const NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: '달력'),
          NavigationDestination(
            icon: Badge(isLabelVisible: inboxCount > 0, label: Text('$inboxCount'), child: const _HomeDot(selected: false)),
            selectedIcon: Badge(isLabelVisible: inboxCount > 0, label: Text('$inboxCount'), child: const _HomeDot(selected: true)),
            label: '홈',
          ),
          const NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: '기록'),
          const NavigationDestination(icon: Icon(Icons.fitness_center_outlined), selectedIcon: Icon(Icons.fitness_center), label: '헬스장'),
        ],
      ),
    );
  }
}

/// 가운데 홈 버튼: 다른 탭보다 눈에 띄게 동그란 포인트색 버튼.
class _HomeDot extends StatelessWidget {
  const _HomeDot({required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? cs.primary : cs.primaryContainer,
        boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: selected ? 0.35 : 0.15), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Icon(selected ? Icons.home_rounded : Icons.home_outlined, color: selected ? cs.onPrimary : cs.onPrimaryContainer, size: 24),
    );
  }
}
