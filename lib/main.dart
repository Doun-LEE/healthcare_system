import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/store_io.dart' if (dart.library.js_interop) 'core/store_web.dart';
import 'firebase_options.dart';
import 'services/cloud_sync.dart';
import 'services/app_update.dart';
import 'services/error_report.dart';
import 'services/supa_sync.dart';
import 'services/web_reload.dart';
import 'state/app_state.dart';
import 'ui/app_theme.dart';
import 'ui/home_shell.dart';
import 'ui/login_screen.dart';
import 'ui/onboarding_screen.dart';
import 'ui/widgets/rest_timer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await CloudSync.init(firebaseOptions);
  } catch (e) {
    CloudSync.initError = e.toString();
  }
  // 잡히지 않은 오류를 Firestore errors/ 에 남긴다(로그인한 사용자만, 세션당 최대 8건).
  if (CloudSync.isConfigured) await ErrorReport.install();
  // Supabase(Postgres) 이중 쓰기. URL·키가 비어 있으면 꺼진 채로 둔다.
  if (CloudSync.isConfigured) await SupaSync.init();
  final state = AppState(await createStore());
  await state.load();
  runApp(FitRoutineApp(state: state));
  if (kIsWeb) _autoUpdateWeb();
}

/// 웹: 서버에 더 새 버전이 올라가 있으면 캐시를 비우고 한 번 새로고침한다(앱을 연 직후라 잃을 게 없다).
Future<void> _autoUpdateWeb() async {
  final deployed = await WebReload.deployedVersion();
  if (deployed == null) return;
  // 서버 빌드와 지금 빌드가 다르면(숫자 크기와 상관없이) 새로고침한다.
  // 번들에 빌드 정보가 없으면(로컬 빌드) 비교할 수 없으니 건너뛴다.
  if (AppUpdate.bundledBuild.isEmpty) return;
  final mine = await AppUpdate.currentVersionAndBuild();
  if (deployed == mine || WebReload.triedFor(deployed)) return;
  WebReload.markTried(deployed);
  await WebReload.hardReload();
}

class FitRoutineApp extends StatelessWidget {
  const FitRoutineApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: state,
      child: Consumer<AppState>(
        builder: (_, s, _) {
          // 프로필에 저장된 앱 디자인(기본·귀여운·상남자)을 루트에서 ThemeData 로 만든다.
          final style = AppThemeStyle.parse(s.currentUser?.theme);
          return MaterialApp(
            scaffoldMessengerKey: AppState.messenger,
            navigatorKey: RestTimer.navKey,
            // 휴식 타이머 시트를 내려도 화면 아래에 작게 남는다.
            builder: (c, child) => Stack(children: [child ?? const SizedBox.shrink(), const Positioned(left: 0, right: 0, bottom: 0, child: RestTimerBar())]),
            title: 'FitRoutine',
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(style, Brightness.light),
            darkTheme: buildAppTheme(style, Brightness.dark),
            themeMode: ThemeMode.system,
            home: !s.authed
                ? const LoginScreen()
                : (s.currentUser!.onboarded ? const HomeShell() : const OnboardingScreen()),
          );
        },
      ),
    );
  }
}
