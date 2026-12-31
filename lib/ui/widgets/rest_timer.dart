import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/ding.dart';
import '../../services/rest_notify.dart';
import '../../state/app_state.dart';
import 'app_sheet.dart';

/// 세트 간 휴식 타이머(앱 전체에 하나). 시트를 내려도 계속 돌고, 화면 아래에 작은 막대로 남는다.
/// 남은 시간을 '끝나는 시각' 기준으로 계산해서, 다른 앱(카톡·인스타)에 다녀와도 그동안 흐른 시간이 반영된다.
class RestTimer extends ChangeNotifier with WidgetsBindingObserver {
  RestTimer._() {
    WidgetsBinding.instance.addObserver(this);
  }
  static final instance = RestTimer._();

  /// 시트를 다시 열 때 쓰는 앱 내비게이터.
  static final navKey = GlobalKey<NavigatorState>();

  DateTime? endsAt;
  int total = 1;
  bool sound = true;

  /// 큰 타이머 시트가 떠 있는지(떠 있으면 아래 막대는 숨긴다).
  bool _sheetOpen = false;
  bool get sheetOpen => _sheetOpen;
  set sheetOpen(bool v) {
    if (_sheetOpen == v) return;
    _sheetOpen = v;
    notifyListeners();
  }

  bool _alerted = false;
  Timer? _timer;

  bool get running => endsAt != null;

  int get remaining {
    final e = endsAt;
    if (e == null) return 0;
    final ms = e.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  bool get done => running && remaining <= 0;

  /// 앱을 나가면 알림창에 남은 시간(안드로이드), 돌아오면 치운다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final e = endsAt;
    if (state == AppLifecycleState.resumed) {
      // 돌아오면 바로 남은 시간을 다시 그린다(백그라운드 동안 멈춘 타이머 보정).
      RestNotify.clear();
      if (e != null) notifyListeners();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (e != null && !done && !_away) {
        _away = true;
        RestNotify.away(e);
      }
      return;
    }
    _away = false;
  }

  bool _away = false;

  void start(int seconds, {bool sound = true}) {
    RestNotify.askPermission();
    this.sound = sound;
    total = seconds.clamp(1, 3600);
    endsAt = DateTime.now().add(Duration(seconds: seconds));
    _alerted = false;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    notifyListeners();
  }

  void add30() {
    final e = endsAt;
    if (e == null) return;
    endsAt = (done ? DateTime.now() : e).add(const Duration(seconds: 30));
    total = (total + 30).clamp(1, 3600);
    _alerted = false;
    notifyListeners();
  }

  void stop() {
    RestNotify.clear();
    _timer?.cancel();
    _timer = null;
    endsAt = null;
    notifyListeners();
  }

  void _tick() {
    final e = endsAt;
    if (e == null) return;
    if (remaining <= 0 && !_alerted) {
      _alerted = true;
      HapticFeedback.heavyImpact();
      // 다른 앱에 있다 한참 뒤 돌아온 경우엔 늦은 소리를 내지 않는다.
      final tooLate = DateTime.now().difference(e).inSeconds > 5;
      if (!tooLate && sound) Ding.play();
    }
    // 끝나고 1분이 지나면 아래 막대도 치운다.
    if (DateTime.now().difference(e).inSeconds > 60) {
      stop();
      return;
    }
    notifyListeners();
  }

  static String format(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// 세트 간 휴식 타이머 시트. 내려도 타이머는 계속 돌고 아래 막대([RestTimerBar])로 남는다.
class RestTimerSheet extends StatelessWidget {
  const RestTimerSheet({super.key});

  static Future<void> show(BuildContext context, int seconds) {
    RestTimer.instance.start(seconds, sound: context.read<AppState>().currentUser?.restSound ?? true);
    return reopen(context);
  }

  /// 돌고 있는 타이머를 크게 다시 보기.
  static Future<void> reopen(BuildContext context) async {
    final t = RestTimer.instance;
    t.sheetOpen = true;
    try {
      await showAppSheet(
        context: context,
        showDragHandle: true,
        builder: (_) => const RestTimerSheet(),
      );
    } finally {
      t.sheetOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: RestTimer.instance,
      builder: (context, _) {
        final t = RestTimer.instance;
        final remaining = t.remaining;
        final done = remaining <= 0;
        final progress = (remaining / t.total).clamp(0.0, 1.0);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(done ? '휴식 끝! 다음 세트' : '휴식 중', style: Theme.of(context).textTheme.titleMedium),
              if (!done)
                Text('아래로 내려도 타이머는 화면 아래에 남아요', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 16),
              SizedBox(
                width: 160,
                height: 160,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 160,
                      height: 160,
                      child: CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 10,
                        color: done ? cs.primary : cs.tertiary,
                        backgroundColor: cs.surfaceContainerHighest,
                      ),
                    ),
                    Text(
                      done ? 'GO' : RestTimer.format(remaining),
                      style: Theme.of(context).textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(onPressed: t.add30, child: const Text('+30초')),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () {
                      t.stop();
                      Navigator.pop(context);
                    },
                    child: Text(done ? '시작' : '건너뛰기'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 시트를 내렸을 때 화면 아래에 남는 작은 휴식 타이머. 누르면 다시 크게.
class RestTimerBar extends StatelessWidget {
  const RestTimerBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: RestTimer.instance,
      builder: (context, _) {
        final t = RestTimer.instance;
        if (!t.running || t.sheetOpen) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final text = Theme.of(context).textTheme;
        final remaining = t.remaining;
        final done = remaining <= 0;
        // 하단 탭 바로 위. (앱 내비게이터 바깥이라 툴팁은 쓰지 않는다.)
        final bottom = MediaQuery.of(context).padding.bottom + 92;
        return Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: Center(
            child: Material(
              elevation: 6,
              color: done ? cs.primary : cs.inverseSurface,
              borderRadius: BorderRadius.circular(28),
              child: InkWell(
                borderRadius: BorderRadius.circular(28),
                onTap: () {
                  final c = RestTimer.navKey.currentContext;
                  if (c != null) RestTimerSheet.reopen(c);
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(done ? Icons.notifications_active : Icons.timer_outlined, size: 18, color: done ? cs.onPrimary : cs.onInverseSurface),
                    const SizedBox(width: 8),
                    Text(
                      done ? '휴식 끝! 다음 세트' : '휴식 ${RestTimer.format(remaining)}',
                      style: text.titleSmall?.copyWith(
                        color: done ? cs.onPrimary : cs.onInverseSurface,
                        fontWeight: FontWeight.bold,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (!done)
                      TextButton(
                        onPressed: t.add30,
                        style: TextButton.styleFrom(foregroundColor: cs.inversePrimary, visualDensity: VisualDensity.compact),
                        child: const Text('+30초'),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: t.stop,
                      icon: Icon(Icons.close, size: 18, color: done ? cs.onPrimary : cs.onInverseSurface),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
