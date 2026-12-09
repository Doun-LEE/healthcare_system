import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'widgets/theme_backdrop.dart';

/// 사용자가 고르는 앱 디자인. 프로필의 `theme` 문자열(id)로 저장된다.
/// 색·모양뿐 아니라 말투(인사·완료 문구·명언)도 테마가 정한다.
enum AppThemeStyle {
  basic('basic', '기본', '깔끔한 흰 바탕 · 차분한 초록 포인트', Icons.circle_outlined),
  cute('cute', '귀여운', '파스텔 핑크 · 동글동글 · 마스코트 헬창애옹 🐱', Icons.favorite_border),
  tough('tough', '상남자', '쇳내·땀내 나는 체육관 · 검정과 불꽃 주황 · 굵은 숫자', Icons.fitness_center),
  marine('marine', '해병대', '빨강·노랑 · 각진 · 악! 기합 가득 · 오도된 말투', Icons.military_tech),
  mono('mono', '모노', '검정·하양·회색만 · 사진 없이 단정하고 심플하게', Icons.contrast);

  const AppThemeStyle(this.id, this.label, this.description, this.icon);
  final String id;
  final String label;
  final String description;
  final IconData icon;

  static AppThemeStyle parse(String? id) =>
      AppThemeStyle.values.firstWhere((e) => e.id == id, orElse: () => AppThemeStyle.basic);

  /// 테마 배경 사진(가공본). 출처는 [photoCredit].
  String? get photo => switch (this) {
        AppThemeStyle.tough => 'assets/themes/tough_bg.jpg',
        AppThemeStyle.marine => 'assets/themes/marine_bg.jpg',
        _ => null,
      };

  /// 모든 화면 뒤에 깔리는 세로 배경 사진([ThemeBackdrop]).
  String? get backdrop => switch (this) {
        AppThemeStyle.basic => null, // 기본은 사진 없이 깔끔하게
        AppThemeStyle.cute => 'assets/themes/cute_bg.jpg',
        AppThemeStyle.tough => 'assets/themes/tough_bg_full.jpg',
        AppThemeStyle.marine => 'assets/themes/marine_bg_full.jpg',
        AppThemeStyle.mono => null,
      };

  /// 배경 사진 출처(라이선스 표시). 잘라내고 색 보정해서 썼다.
  String get photoCredit => switch (this) {
        AppThemeStyle.mono => '',
        AppThemeStyle.basic => '',
        AppThemeStyle.cute => '캐릭터: 헬창애옹·애옹 손그림 원화를 옮겨 그림',
        AppThemeStyle.tough => '배경 사진: Ambitious Studio* | Rick Barrett, Anastase Maragos / Unsplash (Unsplash License), 색 보정',
        AppThemeStyle.marine => '배경 사진: 대한민국 국군 "해병대 교육훈련단 특수수색교육"(2013) / Wikimedia Commons, CC BY-SA 2.0, 잘라내고 색 보정(가공본도 CC BY-SA 2.0) · 캐릭터 원본 사진: Brian Lee / Unsplash (Unsplash License), 채색·합성',
      };

  /// 대표색(시드).
  Color get seed => switch (this) {
        AppThemeStyle.basic => const Color(0xFF7CB342),
        AppThemeStyle.cute => const Color(0xFFF48FB1),
        AppThemeStyle.tough => const Color(0xFFFF5722),
        AppThemeStyle.marine => const Color(0xFFD7263D),
        AppThemeStyle.mono => const Color(0xFF808080),
      };

  /// 모서리 반지름. 카드·입력창·버튼이 모두 이 값을 따른다.
  double get radius => switch (this) {
        AppThemeStyle.basic => 20,
        AppThemeStyle.cute => 28,
        AppThemeStyle.tough => 4,
        AppThemeStyle.marine => 2,
        AppThemeStyle.mono => 12,
      };

  // ───────── 말투 ─────────

  /// 홈 인사. [hour]는 0~23.
  String greeting(int hour, String name, {int? day}) {
    final slot = hour < 5 ? 0 : hour < 11 ? 1 : hour < 17 ? 2 : 3;
    switch (this) {
      case AppThemeStyle.basic:
      case AppThemeStyle.mono:
        return '${const ['늦은 밤이에요', '좋은 아침이에요', '좋은 오후예요', '좋은 저녁이에요'][slot]}, $name님';
      case AppThemeStyle.cute:
        return '${const ['늦은 밤이에요 🌙', '좋은 아침이에요 ☀️', '좋은 오후예요 🍀', '좋은 저녁이에요 ✨'][slot]}, $name님';
      case AppThemeStyle.tough:
        return '${const ['이 시간에 깨어 있나', '일어났으면 들어라', '오후다, 쇠 만질 시간', '저녁이다, 핑계 없다'][slot]}, $name';
      case AppThemeStyle.marine:
        // 해병문학 말투. 같은 시간대라도 날마다 바뀐다.
        final lines = const [
          ['악! 이 시각에 깨어 있는 것은 기열 아니면 해병뿐인 것이다!', '악! 흐흐흐… 아쎄이, 잠이 오지 않는 것이냐?', '악! 심야 점호다 아쎄이! 기열찐빠는 잠이나 자는 것이다!'],
          ['악! 아쎄이! 해병대에 온 것을 환영한다!', '악! 오늘도 오도짜세한 아침이 밝은 것이었다!', '악! 기상!! 기상이다 아쎄이! 해병대 만세!'],
          ['악! 그렇다! 지금은 오후 훈련 시간인 것이었다!', '악! 오도짜세 해병은 점심 먹고 바로 랙으로 가는 것이다!', '악! 오후다 아쎄이! 빠지면 기열인 것이다!'],
          ['악!! 야간 훈련이다 아쎄이!', '악! 퇴근했다고 쉬는 것은 기열이나 하는 것이다!', '악! 저녁이다 아쎄이! 오늘도 쇠질하러 가는 것이다!'],
        ][slot];
        return '${lines[(day ?? DateTime.now().day) % lines.length]} $name 해병! 필승!';
    }
  }

  /// 운동 완료 버튼.
  String finishButton(int percent) => switch (this) {
        AppThemeStyle.basic || AppThemeStyle.mono => '운동 완료 ($percent%)',
        AppThemeStyle.cute => '오늘도 해냈어요 🎉 ($percent%)',
        AppThemeStyle.tough => '끝장냈다 ($percent%)',
        AppThemeStyle.marine => '악!! 임무 완수 보고 ($percent%) 필승!',
      };

  /// 완료된 날의 머리 문구.
  String finishedLine(int percent) => switch (this) {
        AppThemeStyle.basic || AppThemeStyle.mono => '완료됨 · $percent% 수행',
        AppThemeStyle.cute => '완료! $percent% 해냈어요 🎀',
        AppThemeStyle.tough => '박살 · $percent% 수행',
        AppThemeStyle.marine => '악!! 임무 완수! 빨간 명찰 값 한 것이다 · $percent% 필승!',
      };

  /// 휴식일로 표시했을 때 한마디(테마 말투).
  String restLine(String date) => switch (this) {
        AppThemeStyle.marine => '악!! 해병이 쉬게 되어 있나?! … $date 휴식, 계획된 휴식이면 인정한다! 내일은 두 배로 실시!!',
        AppThemeStyle.tough => '$date 휴식. 쉬는 것도 계획이다. 대신 다음 날은 핑계 없다.',
        AppThemeStyle.cute => '$date 푹 쉬는 날로 표시했어요 🛌',
        AppThemeStyle.basic || AppThemeStyle.mono => '$date 휴식일로 표시했어요.',
      };

  /// 테마별 오늘의 한마디 묶음. 날짜로 하나를 고른다.
  List<String> get quotes => switch (this) {
        AppThemeStyle.basic || AppThemeStyle.mono => _basicQuotes,
        AppThemeStyle.cute => _cuteQuotes,
        AppThemeStyle.tough => _toughQuotes,
        AppThemeStyle.marine => _marineQuotes,
      };

  String quoteFor(DateTime d) {
    final q = quotes;
    return q[(d.year * 366 + d.month * 31 + d.day) % q.length];
  }
}

/// 지금 적용 중인 테마(프로필의 theme). 위젯에서 말투·마스코트를 고를 때 쓴다.
AppThemeStyle themeStyleOf(BuildContext context) =>
    AppThemeStyle.parse(context.select<AppState, String?>((s) => s.currentUser?.theme));

const _basicQuotes = [
  '오늘 안 하면 내일은 두 배로 힘들다.',
  '근육은 거짓말을 하지 않는다. 한 만큼 돌아온다.',
  '가장 무거운 무게는 헬스장 문이다. 이미 들어왔으면 반은 끝났다.',
  '어제의 나보다 2.5kg만 더. 그게 쌓이면 다른 사람이 된다.',
  '동기부여는 시작하게 하고, 습관은 계속하게 한다.',
  '쉬는 것도 훈련이다. 단, 계획된 휴식만.',
  '마지막 두 개 반복이 몸을 바꾼다.',
  '헬스장에서 흘린 땀은 절대 배신하지 않는다.',
  '폼이 무너지면 세트를 끝내라. 자존심은 무게보다 싸다.',
  '하루 2시간이 아니라, 매주 꾸준한 3일이 몸을 만든다.',
  '오늘의 핑계는 내일의 후회다.',
  '가벼운 날도 있다. 그래도 온 사람이 이긴다.',
  '강해지는 데 지름길은 없다. 하지만 멈추지 않는 길은 있다.',
  '세트 사이 휴식은 쉬는 시간이 아니라 다음 세트 준비 시간이다.',
  '몸은 당신이 먹고, 자고, 든 것의 합이다.',
  '첫 세트는 몸을 깨우고, 마지막 세트는 몸을 바꾼다.',
  '비교할 대상은 옆 사람이 아니라 지난주의 나다.',
  '못 든 날은 실패가 아니라 데이터다. 다음엔 조정하면 된다.',
  '운동은 의지로 시작하고 루틴으로 완성된다.',
  '통증은 피하고, 불편함은 견뎌라. 그 차이를 아는 게 경험이다.',
  '오늘 1%만 더. 1년이면 37배다.',
  '하체 하는 날을 빼먹는 사람은 반쪽짜리 몸을 얻는다.',
  '물 마셔라. 단백질 먹어라. 자라. 그리고 들어라.',
  '기록하지 않은 운동은 기억되지 않는다.',
  '벤치 숫자는 내려갈 수 있어도, 다시 오는 사람은 결국 올라간다.',
  '지금 들기 싫은 그 세트가 제일 효과 좋은 세트다.',
  '좋은 날엔 PR을, 나쁜 날엔 출석을.',
  '루틴을 믿어라. 기분은 매일 바뀌지만 계획은 안 바뀐다.',
  '파트너가 있으면 마지막 한 개가 두 개가 된다.',
  '근성장은 헬스장에서 시작해서 침대에서 끝난다.',
  '어깨 넓이는 레터럴 레이즈 횟수에 비례한다.',
];

const _cuteQuotes = [
  '오늘도 왔구나! 그것만으로 반은 했어 🐣',
  '한 세트만 더 하면 애옹이가 춤출게 💃',
  '무거우면 가볍게, 대신 꾸준히! 🌱',
  '물 한 모금 마시고 가자 💧',
  '어제보다 조금만 더. 조금이면 충분해 🍀',
  '힘든 세트 뒤엔 꼭 칭찬해 주기 🎀',
  '폼이 예쁜 게 제일 멋있어 ✨',
  '쉬는 날도 열심히 쉬는 거야 😴',
  '오늘 흘린 땀은 내일의 반짝임 🌟',
  '못 들어도 괜찮아, 다음에 들면 되지 🐾',
  '하체 날도 사랑해 주기 🍑',
  '단백질 챙겼어? 애옹이는 츄르 챙겼어 🐟',
  '기록 남기면 나중에 뿌듯함 두 배 📒',
  '친구랑 같이 하면 마지막 한 개가 두 개 👯',
  '오늘의 나, 참 잘했어요 도장 쾅 🏅',
];

const _toughQuotes = [
  '쇠는 핑계를 안 듣는다.',
  '땀이 안 나면 운동이 아니라 산책이다.',
  '마지막 한 개가 진짜 첫 번째다.',
  '무게가 무서우면 네가 가벼운 거다.',
  '오늘 안 들면 어제 든 게 사라진다.',
  '하체 빼먹는 놈은 상체도 못 키운다.',
  '아프면 쉬고, 힘들면 든다. 구분해라.',
  '세트 중간에 폰 보지 마라. 쇠가 식는다.',
  '랙에 걸린 바벨은 널 기다리지 않는다.',
  '근육은 울면서 자란다. 네가 울 차례다.',
  '기록 안 하면 그 세트는 없던 거다.',
  '출석이 재능을 이긴다. 매번.',
  '숨이 턱까지 차야 세트 하나다.',
  '무게 내리는 건 패배가 아니다. 안 오는 게 패배다.',
  '한 번 더. 그 한 번이 다음 달 너다.',
];

const _marineQuotes = [
  '악!! 아쎄이, 바벨 앞에서 뭐 하는 것이냐! 해병은 물러서지 않는 것이다!',
  '악! 기열!! 안 되면 될 때까지, 한 세트 더 하는 것이다!',
  '악! 땀은 피를 아끼고 세트는 핑계를 지운다! 필승!',
  '악! 하체 훈련 미실시 아쎄이는 빨간 명찰 반납하는 것이다!',
  '악! 기합 넣고 랙에 올라간다, 실시!! 필승!!',
  '악! 오늘 임무는 오늘 완수! 내일 임무는 내일 완수! 그것이 해병인 것이다!',
  '악! 휴식도 훈련이다. 단, 계획된 휴식만! 침대에서 핑계 대는 아쎄이는 기열!',
  '악! 귀신 잡는 해병, 오늘은 PR 잡는 것이다!',
  '악! 한 번 해병은 영원한 헬창! 전역은 있어도 탈퇴는 없다!',
  '악! 무게 앞에서 떨지 않는다! 떠는 건 오직 근육뿐인 것이다!',
  '악! 물 마시고 단백질 보급, 실시! 보급 미실시 아쎄이는 근손실로 처벌한다!',
  '악! 기록 미작성 운동은 운동으로 인정 안 한다! 군번줄 걸고 적는 것이다!',
  '악! 파트너는 전우다! 마지막 한 개는 같이 드는 것이다! 한 번 해병은 영원한 해병!',
  '악! 폼 무너지면 즉시 세트 종료! 부상은 적이고 적은 섬멸하는 것이다!',
  '악! 오늘도 출석 완료! 해병 정신 이상 무! 근육 이상 무!',
  '악!! 이 아쎄이, 그 무게로 되겠나?! 원판 한 장 더 꽂는 것이다!',
  '악! 기수 열외 없다! 선임도 후임도 오늘은 하체인 것이다!',
  '악! 빨간 명찰 달았으면 랙 앞에서 도망 안 간다! 도망은 기열!',
  '악! 팔각모 눌러쓰고 벤치로 돌격, 실시!! 귀신 잡는 해병!!',
  '악! 쉬는 시간 끝! 아쎄이, 랙으로 복귀하는 것이다!',
  '악! 땀으로 샤워, 단백질로 보급, 침대로 복귀! 그것이 해병의 하루인 것이다!',
  '악!! 어깨가 좁다고? 레터럴 레이즈 100개면 팔각모가 작아지는 것이다!',
  '악! 벤치 숫자 떨어졌다고 울지 마라! 해병은 다시 와서 올리는 것이다! 기열!',
  '악! 오늘 1%만 더! 1년이면 37배! 해병 산수는 틀리지 않는 것이다!',
  '악! 이 아쎄이, 폰 보지 마라! 세트 사이에 쇠가 식는 것이다!',
  '악! 유산소도 훈련이다! 천국의 계단은 해병에게 그냥 계단인 것이다! 필승!',
  '악! 스트레칭은 정찰이다! 정찰 없이 돌격하는 아쎄이는 부상당하는 것이다!',
  '악!! 선임 해병 무게 보고 쫄았나?! 다음 달 네 무게인 것이다!',
  '악!! 해병이 그것도 못 하나?! 못 하면 될 때까지 하는 것이 해병인 것이다!',
  '악!! 해병이 마지막 한 개를 빼게 되어 있나?! 빼는 것은 기열이나 하는 것이다!',
  '악!! 해병이 하체를 빼게 되어 있나?! 하체 미실시는 해병 정신 미실시인 것이다!',
  '악!! 해병이 그 무게도 못 드나?! 원판이 너를 비웃고 있는 것이다!',
  '악!! 해병이 세트 중간에 앉게 되어 있나?! 앉는 것은 세트가 끝난 다음인 것이다!',
  '악!! 해병이 유산소에서 도망가게 되어 있나?! 천국의 계단 정상까지 돌격하는 것이다!',
  '악!! 해병이 춥다고 헬스장을 빼게 되어 있나?! 해병은 한겨울 바다에도 들어가는 것이다!',
  '악!! 해병이 비 온다고 운동을 쉬게 되어 있나?! 비는 땀을 식혀 주는 보급인 것이다!',
  '악!! 해병이 졸리다고 운동을 미루게 되어 있나?! 잠은 근육이 다 크고 나서 자는 것이다!',
  '악!! 해병이 스쿼트 깊이를 속이게 되어 있나?! 엉덩이는 무릎 아래로 내려가는 것이다!',
  '악!! 해병이 무게 앞에서 한숨 쉬게 되어 있나?! 한숨 대신 기합을 넣는 것이다!',
  '악!! 해병이 폼롤러 하나를 못 견디나?! 아픈 것은 근육이 살아 있다는 보고인 것이다!',
  '악!! 해병이 단백질 보급을 빼먹게 되어 있나?! 보급 없는 작전은 실패한 작전인 것이다!',
  '악!! 해병이 고작 그거 들고 땀이 안 나나?! 땀이 안 나면 무게가 아니라 장식인 것이다!',
  '악!! 해병이 핑계를 대게 되어 있나?! 해병 사전에 핑계라는 단어는 기재되지 않은 것이다!',
  '악!! 해병이 랙 앞에서 폰 들고 서 있게 되어 있나?! 폰은 내려놓고 바벨을 드는 것이다!',
  '악!! 해병이 파트너 보조 없이는 못 드나?! 보조는 마지막 한 개를 위한 것이다!',
  '악!! 해병이 기록을 안 적게 되어 있나?! 적지 않은 무게는 들지 않은 무게인 것이다!',
  '악!! 해병이 오늘 운동을 내일로 미루게 되어 있나?! 내일은 내일의 훈련이 있는 것이다!',
  '악!! 해병이 그것도 못 하나?! 다시! 실시!! 필승!!',
];


/// 테마 하나를 ThemeData 로 만든다. 세 디자인 모두 라이트/다크를 지원한다.
ThemeData buildAppTheme(AppThemeStyle style, Brightness brightness) {
  final t = _modernize(_buildBaseTheme(style, brightness), style);
  // 화면 배경은 테마별 그림(ThemeBackdrop)이 페이지마다 깔리므로 Scaffold 는 투명하게.
  const defaults = PageTransitionsTheme();
  return t.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final p in TargetPlatform.values)
        p: BackdropPageTransitionsBuilder(style, defaults.builders[p] ?? const ZoomPageTransitionsBuilder()),
    }),
  );
}

ThemeData _buildBaseTheme(AppThemeStyle style, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final r = style.radius;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

  final ColorScheme scheme;
  switch (style) {
    case AppThemeStyle.basic:
      // 깔끔한 바탕: 거의 흰(다크는 거의 검정) 바탕에 카드는 한 톤 밝게, 포인트만 초록.
      scheme = ColorScheme.fromSeed(seedColor: style.seed, brightness: brightness).copyWith(
        surface: dark ? const Color(0xFF111311) : const Color(0xFFF5F6F4),
        surfaceContainerLowest: dark ? const Color(0xFF0B0C0B) : Colors.white,
        surfaceContainerLow: dark ? const Color(0xFF1B1E1B) : Colors.white,
        surfaceContainer: dark ? const Color(0xFF212521) : const Color(0xFFEEF0EC),
        surfaceContainerHigh: dark ? const Color(0xFF2A2E2A) : const Color(0xFFE6E9E4),
        surfaceContainerHighest: dark ? const Color(0xFF343934) : const Color(0xFFDDE1DA),
        surfaceTint: Colors.transparent,
      );
    case AppThemeStyle.cute:
      scheme = ColorScheme.fromSeed(
        seedColor: style.seed,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      ).copyWith(
        // 파스텔: 라이트는 아주 연한 분홍 바탕, 다크는 살짝 보랏빛 도는 부드러운 어둠.
        surface: dark ? const Color(0xFF221B22) : const Color(0xFFFFF6F9),
        surfaceContainerLowest: dark ? const Color(0xFF1A1419) : Colors.white,
        surfaceContainerLow: dark ? const Color(0xFF2B2229) : const Color(0xFFFFEEF3),
        surfaceContainer: dark ? const Color(0xFF32282F) : const Color(0xFFFFE4EC),
        surfaceContainerHigh: dark ? const Color(0xFF3B2F38) : const Color(0xFFFFDAE5),
        surfaceContainerHighest: dark ? const Color(0xFF463841) : const Color(0xFFFFCFDE),
        primary: dark ? const Color(0xFFFFB1C8) : const Color(0xFFD9567F),
        onPrimary: dark ? const Color(0xFF5A1B33) : Colors.white,
        primaryContainer: dark ? const Color(0xFF7A3A52) : const Color(0xFFFFD9E3),
        onPrimaryContainer: dark ? const Color(0xFFFFD9E3) : const Color(0xFF3F0019),
        secondary: dark ? const Color(0xFFB8E0C8) : const Color(0xFF5E9C7A),
        secondaryContainer: dark ? const Color(0xFF3E5A4A) : const Color(0xFFD8F3E3),
        onSecondaryContainer: dark ? const Color(0xFFD8F3E3) : const Color(0xFF0E3522),
        tertiary: dark ? const Color(0xFFCDBDF7) : const Color(0xFF8B6FD0),
        tertiaryContainer: dark ? const Color(0xFF4D3D78) : const Color(0xFFEDE4FF),
      );
    case AppThemeStyle.tough:
      final base = ColorScheme.fromSeed(
        seedColor: style.seed,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
        contrastLevel: 1.0,
      );
      scheme = dark
          ? base.copyWith(
              // 쇳덩이 체육관: 거의 검정에 녹슨 철 느낌의 따뜻한 회색, 포인트는 불꽃 주황.
              surface: const Color(0xFF0F0D0C),
              surfaceContainerLowest: const Color(0xFF080706),
              surfaceContainerLow: const Color(0xFF181412),
              surfaceContainer: const Color(0xFF1F1A17),
              surfaceContainerHigh: const Color(0xFF28211D),
              surfaceContainerHighest: const Color(0xFF342A25),
              onSurface: const Color(0xFFF3EEE9),
              onSurfaceVariant: const Color(0xFFBFB3A9),
              outline: const Color(0xFF7A6B60),
              outlineVariant: const Color(0xFF3F352F),
              primary: const Color(0xFFFF6A2B),
              onPrimary: Colors.black,
              primaryContainer: const Color(0xFF7A2A0C),
              onPrimaryContainer: const Color(0xFFFFDBCB),
              secondary: const Color(0xFFE5DED6),
              secondaryContainer: const Color(0xFF3F352F),
              onSecondaryContainer: const Color(0xFFF3EEE9),
              tertiary: const Color(0xFFFFC107),
              tertiaryContainer: const Color(0xFF5A4300),
              onTertiaryContainer: const Color(0xFFFFE6A3),
            )
          : base.copyWith(
              // 라이트: 분필 가루 묻은 콘크리트 회색 + 검정 글자 + 녹슨 주황 포인트.
              surface: const Color(0xFFF2EFEB),
              surfaceContainerLowest: Colors.white,
              surfaceContainerLow: const Color(0xFFE8E3DD),
              surfaceContainer: const Color(0xFFDDD6CF),
              surfaceContainerHigh: const Color(0xFFD0C8C0),
              surfaceContainerHighest: const Color(0xFFC3BAB1),
              onSurface: const Color(0xFF141110),
              onSurfaceVariant: const Color(0xFF473F3A),
              outline: const Color(0xFF5F554E),
              outlineVariant: const Color(0xFFA39A92),
              primary: const Color(0xFFD1400F),
              onPrimary: Colors.white,
              primaryContainer: const Color(0xFFFFD2C0),
              onPrimaryContainer: const Color(0xFF3B0E00),
              secondary: const Color(0xFF221D1A),
              secondaryContainer: const Color(0xFFD0C8C0),
              onSecondaryContainer: const Color(0xFF141110),
              tertiary: const Color(0xFF9A6A00),
              tertiaryContainer: const Color(0xFFFFE6A3),
              onTertiaryContainer: const Color(0xFF2B1F00),
            );
    case AppThemeStyle.marine:
      final base = ColorScheme.fromSeed(
        seedColor: style.seed,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
        contrastLevel: 0.5,
      );
      scheme = dark
          ? base.copyWith(
              // 야간: 국방색 어둠 바탕, 빨간 명찰(빨강 바탕·노란 글씨) 포인트, 올리브 카드.
              surface: const Color(0xFF12150E),
              surfaceContainerLowest: const Color(0xFF0B0D08),
              surfaceContainerLow: const Color(0xFF1A1E14),
              surfaceContainer: const Color(0xFF21271A),
              surfaceContainerHigh: const Color(0xFF2A3121),
              surfaceContainerHighest: const Color(0xFF343C29),
              onSurface: const Color(0xFFF1ECDC),
              onSurfaceVariant: const Color(0xFFC9C2A8),
              outline: const Color(0xFF8A8466),
              outlineVariant: const Color(0xFF3F4630),
              primary: const Color(0xFFE0283E),
              onPrimary: const Color(0xFFFFD200),
              primaryContainer: const Color(0xFF3E4A2A),
              onPrimaryContainer: const Color(0xFFFFE27A),
              secondary: const Color(0xFFFFD200),
              onSecondary: const Color(0xFF1C1A0E),
              secondaryContainer: const Color(0xFF5A4A00),
              onSecondaryContainer: const Color(0xFFFFE89A),
              tertiary: const Color(0xFFB9A77A),
              tertiaryContainer: const Color(0xFF3A3524),
              onTertiaryContainer: const Color(0xFFEDE3C2),
            )
          : base.copyWith(
              // 주간: IBS 훈련장 모래색 바탕, 빨간 명찰(빨강·노랑), 국방색(올리브) 카드.
              surface: const Color(0xFFEDE6D3),
              surfaceContainerLowest: const Color(0xFFF7F2E4),
              surfaceContainerLow: const Color(0xFFE4DCC5),
              surfaceContainer: const Color(0xFFDAD1B7),
              surfaceContainerHigh: const Color(0xFFCFC5A8),
              surfaceContainerHighest: const Color(0xFFC3B898),
              onSurface: const Color(0xFF1A1A12),
              onSurfaceVariant: const Color(0xFF4A4734),
              outline: const Color(0xFF6B6650),
              outlineVariant: const Color(0xFFADA588),
              primary: const Color(0xFFC8102E),
              onPrimary: const Color(0xFFFFD200),
              primaryContainer: const Color(0xFF4A5A32),
              onPrimaryContainer: const Color(0xFFFFE27A),
              secondary: const Color(0xFFE0B400),
              onSecondary: const Color(0xFF1C1A0E),
              secondaryContainer: const Color(0xFFFFE27A),
              onSecondaryContainer: const Color(0xFF2E2600),
              tertiary: const Color(0xFF5B5233),
              tertiaryContainer: const Color(0xFFCFC5A8),
              onTertiaryContainer: const Color(0xFF221F12),
            );
    case AppThemeStyle.mono:
      // 검정·하양·회색만. 강조도 검정(다크는 하양) 하나.
      scheme = dark
          ? const ColorScheme(
              brightness: Brightness.dark,
              surface: Color(0xFF0E0E0E),
              surfaceContainerLowest: Color(0xFF000000),
              surfaceContainerLow: Color(0xFF181818),
              surfaceContainer: Color(0xFF202020),
              surfaceContainerHigh: Color(0xFF2A2A2A),
              surfaceContainerHighest: Color(0xFF353535),
              onSurface: Color(0xFFF2F2F2),
              onSurfaceVariant: Color(0xFFAAAAAA),
              outline: Color(0xFF777777),
              outlineVariant: Color(0xFF333333),
              primary: Color(0xFFF2F2F2),
              onPrimary: Color(0xFF111111),
              primaryContainer: Color(0xFF3A3A3A),
              onPrimaryContainer: Color(0xFFF2F2F2),
              secondary: Color(0xFFC8C8C8),
              onSecondary: Color(0xFF111111),
              secondaryContainer: Color(0xFF2E2E2E),
              onSecondaryContainer: Color(0xFFEEEEEE),
              tertiary: Color(0xFF9E9E9E),
              onTertiary: Color(0xFF111111),
              tertiaryContainer: Color(0xFF2A2A2A),
              onTertiaryContainer: Color(0xFFEEEEEE),
              error: Color(0xFFF2F2F2),
              onError: Color(0xFF111111),
              errorContainer: Color(0xFF444444),
              onErrorContainer: Color(0xFFF2F2F2),
              inverseSurface: Color(0xFFEEEEEE),
              onInverseSurface: Color(0xFF111111),
              inversePrimary: Color(0xFF333333),
              surfaceTint: Colors.transparent,
            )
          : const ColorScheme(
              brightness: Brightness.light,
              surface: Color(0xFFF4F4F4),
              surfaceContainerLowest: Color(0xFFFFFFFF),
              surfaceContainerLow: Color(0xFFFFFFFF),
              surfaceContainer: Color(0xFFEEEEEE),
              surfaceContainerHigh: Color(0xFFE4E4E4),
              surfaceContainerHighest: Color(0xFFD9D9D9),
              onSurface: Color(0xFF111111),
              onSurfaceVariant: Color(0xFF555555),
              outline: Color(0xFF8A8A8A),
              outlineVariant: Color(0xFFD0D0D0),
              primary: Color(0xFF111111),
              onPrimary: Color(0xFFFFFFFF),
              primaryContainer: Color(0xFFE0E0E0),
              onPrimaryContainer: Color(0xFF111111),
              secondary: Color(0xFF444444),
              onSecondary: Color(0xFFFFFFFF),
              secondaryContainer: Color(0xFFE6E6E6),
              onSecondaryContainer: Color(0xFF111111),
              tertiary: Color(0xFF666666),
              onTertiary: Color(0xFFFFFFFF),
              tertiaryContainer: Color(0xFFEEEEEE),
              onTertiaryContainer: Color(0xFF111111),
              error: Color(0xFF111111),
              onError: Color(0xFFFFFFFF),
              errorContainer: Color(0xFFDDDDDD),
              onErrorContainer: Color(0xFF111111),
              inverseSurface: Color(0xFF1A1A1A),
              onInverseSurface: Color(0xFFF2F2F2),
              inversePrimary: Color(0xFFDDDDDD),
              surfaceTint: Colors.transparent,
            );
  }

  final theme = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(style == AppThemeStyle.cute ? 18 : r)),
    ),
    cardTheme: CardThemeData(elevation: 0, color: scheme.surfaceContainerLow, shape: shape),
  );

  switch (style) {
    case AppThemeStyle.basic:
      return theme.copyWith(
        scaffoldBackgroundColor: scheme.surface,
        appBarTheme: AppBarTheme(backgroundColor: scheme.surface, foregroundColor: scheme.onSurface, surfaceTintColor: Colors.transparent),
        cardTheme: theme.cardTheme.copyWith(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
        ),
        navigationBarTheme: NavigationBarThemeData(backgroundColor: scheme.surfaceContainerLow, surfaceTintColor: Colors.transparent),
      );

    case AppThemeStyle.mono:
      final line = BorderSide(color: scheme.outlineVariant);
      return theme.copyWith(
        scaffoldBackgroundColor: scheme.surface,
        appBarTheme: AppBarTheme(
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
          surfaceTintColor: Colors.transparent,
          shape: Border(bottom: line),
        ),
        cardTheme: theme.cardTheme.copyWith(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r), side: line),
        ),
        chipTheme: theme.chipTheme.copyWith(side: line),
        segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(selectedBackgroundColor: scheme.primary, selectedForegroundColor: scheme.onPrimary)),
        floatingActionButtonTheme: FloatingActionButtonThemeData(backgroundColor: scheme.primary, foregroundColor: scheme.onPrimary, elevation: 0),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: scheme.primary,
          iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(color: s.contains(WidgetState.selected) ? scheme.onPrimary : scheme.onSurfaceVariant),
          ),
        ),
        progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary, linearTrackColor: scheme.surfaceContainerHighest),
        dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1),
      );

    case AppThemeStyle.cute:
      // 글자는 조금 통통하게(굵기 한 단계 위), 자간을 살짝 넓혀 부드럽게.
      final t = theme.textTheme;
      TextStyle? soft(TextStyle? s, {double spacing = 0.2}) =>
          s?.copyWith(letterSpacing: spacing, fontWeight: FontWeight.w600, height: 1.25);
      final textTheme = t.copyWith(
        displayLarge: soft(t.displayLarge),
        displayMedium: soft(t.displayMedium),
        displaySmall: soft(t.displaySmall),
        headlineLarge: soft(t.headlineLarge),
        headlineMedium: soft(t.headlineMedium),
        headlineSmall: soft(t.headlineSmall),
        titleLarge: soft(t.titleLarge, spacing: 0.3),
        titleMedium: soft(t.titleMedium, spacing: 0.3),
        titleSmall: soft(t.titleSmall, spacing: 0.3),
        labelLarge: soft(t.labelLarge, spacing: 0.4),
      );
      const stadium = StadiumBorder();
      return theme.copyWith(
        textTheme: textTheme,
        scaffoldBackgroundColor: scheme.surface,
        appBarTheme: AppBarTheme(
          backgroundColor: scheme.surface,
          foregroundColor: scheme.onSurface,
          centerTitle: true,
          titleTextStyle: textTheme.titleLarge?.copyWith(color: scheme.primary),
        ),
        chipTheme: theme.chipTheme.copyWith(shape: stadium, side: BorderSide(color: scheme.outlineVariant)),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: stadium)),
        elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(shape: stadium)),
        outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: stadium)),
        textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: stadium)),
        segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(shape: stadium, selectedBackgroundColor: scheme.primary, selectedForegroundColor: scheme.onPrimary)),
        floatingActionButtonTheme: FloatingActionButtonThemeData(shape: stadium, backgroundColor: scheme.primaryContainer),
        dialogTheme: DialogThemeData(shape: shape),
        bottomSheetTheme: BottomSheetThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(r))),
        ),
        snackBarTheme: SnackBarThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r)),
          behavior: SnackBarBehavior.floating,
        ),
        navigationBarTheme: NavigationBarThemeData(
          indicatorShape: stadium,
          backgroundColor: scheme.surfaceContainerLow,
          labelTextStyle: WidgetStatePropertyAll(textTheme.labelMedium),
        ),
        listTileTheme: ListTileThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
        popupMenuTheme: PopupMenuThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
        sliderTheme: theme.sliderTheme.copyWith(trackHeight: 8),
        dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      );

    case AppThemeStyle.tough:
    case AppThemeStyle.marine:
      // 숫자·제목은 아주 굵게, 자간은 좁게. 모서리는 거의 직각.
      final marine = style == AppThemeStyle.marine;
      final t = theme.textTheme;
      const tabular = [FontFeature.tabularFigures()];
      TextStyle? heavy(TextStyle? s, {double spacing = -0.5}) =>
          s?.copyWith(fontWeight: FontWeight.w900, letterSpacing: spacing, fontFeatures: tabular);
      TextStyle? bold(TextStyle? s) => s?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.2);
      final textTheme = t.copyWith(
        displayLarge: heavy(t.displayLarge, spacing: -1.5),
        displayMedium: heavy(t.displayMedium, spacing: -1),
        displaySmall: heavy(t.displaySmall, spacing: -1),
        headlineLarge: heavy(t.headlineLarge, spacing: -1),
        headlineMedium: heavy(t.headlineMedium),
        headlineSmall: heavy(t.headlineSmall),
        titleLarge: heavy(t.titleLarge),
        titleMedium: bold(t.titleMedium),
        titleSmall: bold(t.titleSmall),
        labelLarge: bold(t.labelLarge)?.copyWith(letterSpacing: 0.6),
        bodyLarge: t.bodyLarge?.copyWith(fontFeatures: tabular),
        bodyMedium: t.bodyMedium?.copyWith(fontFeatures: tabular),
      );
      final sharp = RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
      return theme.copyWith(
        textTheme: textTheme,
        scaffoldBackgroundColor: scheme.surface,
        appBarTheme: AppBarTheme(
          backgroundColor: marine ? scheme.primary : scheme.surface,
          foregroundColor: marine ? scheme.onPrimary : scheme.onSurface,
          titleTextStyle: textTheme.titleLarge?.copyWith(color: marine ? scheme.onPrimary : scheme.onSurface),
          // 해병대: 빨간 명찰처럼 아래에 노란 줄.
          shape: marine ? const Border(bottom: BorderSide(color: Color(0xFFFFD200), width: 3)) : null,
        ),
        cardTheme: theme.cardTheme.copyWith(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(r),
            // 해병대: 카드 왼쪽에 빨간 명찰 줄. 상남자: 쇠 테두리.
            side: marine ? BorderSide.none : BorderSide(color: scheme.outlineVariant),
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(shape: sharp, side: BorderSide(color: scheme.outline)),
        filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: sharp, textStyle: textTheme.labelLarge)),
        elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(shape: sharp, textStyle: textTheme.labelLarge)),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(shape: sharp, side: BorderSide(color: scheme.outline, width: 1.5), textStyle: textTheme.labelLarge),
        ),
        textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: sharp, textStyle: textTheme.labelLarge)),
        segmentedButtonTheme: SegmentedButtonThemeData(style: SegmentedButton.styleFrom(shape: sharp, side: BorderSide(color: scheme.outline), selectedBackgroundColor: scheme.primary, selectedForegroundColor: scheme.onPrimary)),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          shape: sharp,
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
        ),
        dialogTheme: DialogThemeData(shape: sharp),
        bottomSheetTheme: BottomSheetThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(r))),
        ),
        snackBarTheme: SnackBarThemeData(shape: sharp),
        navigationBarTheme: NavigationBarThemeData(
          indicatorShape: sharp,
          // 해병대: 국방색 바, 선택 탭은 빨간 명찰에 노란 아이콘.
          backgroundColor: marine ? (dark ? const Color(0xFF1A1E14) : const Color(0xFF2F3A22)) : scheme.surfaceContainerLow,
          indicatorColor: scheme.primary,
          iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(color: s.contains(WidgetState.selected) ? scheme.onPrimary : (marine ? const Color(0xFFD9D0B2) : scheme.onSurfaceVariant)),
          ),
          labelTextStyle: WidgetStateProperty.resolveWith((s) => textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: marine ? (s.contains(WidgetState.selected) ? const Color(0xFFFFD200) : const Color(0xFFD9D0B2)) : null)),
        ),
        listTileTheme: ListTileThemeData(shape: sharp),
        popupMenuTheme: PopupMenuThemeData(shape: sharp),
        progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary, linearTrackColor: scheme.surfaceContainerHighest),
        sliderTheme: theme.sliderTheme.copyWith(trackHeight: 6),
        dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1),
      );
  }
}

/// 모든 디자인에 공통으로 얹는 요즘 스타일: 넉넉한 버튼, 배경을 채운 입력창, 떠 있는 알림,
/// 굵고 자간 좁은 제목, 납작한 앱바. 테마마다 정한 모양·색은 그대로 두고 비어 있는 것만 채운다.
ThemeData _modernize(ThemeData t, AppThemeStyle style) {
  final cs = t.colorScheme;
  final r = style.radius;
  final soft = style == AppThemeStyle.basic || style == AppThemeStyle.mono;
  // 제목: 기본·모노는 굵게 + 자간 좁게(다른 테마는 자기 글꼴 성격 유지).
  var text = t.textTheme;
  if (soft) {
    TextStyle? tight(TextStyle? s, FontWeight w, double ls) => s?.copyWith(fontWeight: w, letterSpacing: ls);
    text = text.copyWith(
      displaySmall: tight(text.displaySmall, FontWeight.w800, -1),
      headlineLarge: tight(text.headlineLarge, FontWeight.w800, -0.8),
      headlineMedium: tight(text.headlineMedium, FontWeight.w800, -0.6),
      headlineSmall: tight(text.headlineSmall, FontWeight.w700, -0.5),
      titleLarge: tight(text.titleLarge, FontWeight.w700, -0.4),
      titleMedium: tight(text.titleMedium, FontWeight.w700, -0.2),
      titleSmall: tight(text.titleSmall, FontWeight.w600, -0.1),
      labelLarge: tight(text.labelLarge, FontWeight.w600, 0),
    );
  }
  final btnShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(r >= 16 ? 14 : r));
  ButtonStyle common() => ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(64, 46)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
        shape: WidgetStatePropertyAll(btnShape),
        textStyle: WidgetStatePropertyAll(text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
      );
  ButtonStyle merged(ButtonStyle? own) => own == null ? common() : own.merge(common());
  final fieldRadius = BorderRadius.circular(style == AppThemeStyle.cute ? 18 : (r >= 12 ? 14 : r));
  OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: fieldRadius, borderSide: BorderSide(color: c, width: w));
  final nav = t.navigationBarTheme;
  return t.copyWith(
    textTheme: text,
    appBarTheme: t.appBarTheme.copyWith(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: t.appBarTheme.titleTextStyle ?? text.titleLarge?.copyWith(color: cs.onSurface, fontSize: 21),
    ),
    filledButtonTheme: FilledButtonThemeData(style: merged(t.filledButtonTheme.style)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: merged(t.elevatedButtonTheme.style)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: merged(t.outlinedButtonTheme.style)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.45),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: field(Colors.transparent),
      enabledBorder: field(cs.outlineVariant.withValues(alpha: 0.5)),
      focusedBorder: field(cs.primary, 1.6),
      errorBorder: field(cs.error),
      focusedErrorBorder: field(cs.error, 1.6),
    ),
    cardTheme: t.cardTheme.copyWith(clipBehavior: Clip.antiAlias),
    snackBarTheme: t.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      shape: t.snackBarTheme.shape ?? RoundedRectangleBorder(borderRadius: BorderRadius.circular(r >= 12 ? 14 : r)),
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    ),
    dialogTheme: t.dialogTheme.copyWith(
      shape: t.dialogTheme.shape ?? RoundedRectangleBorder(borderRadius: BorderRadius.circular(r >= 12 ? 24 : r)),
    ),
    bottomSheetTheme: t.bottomSheetTheme.copyWith(
      shape: t.bottomSheetTheme.shape ?? RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(r >= 12 ? 24 : r))),
      showDragHandle: t.bottomSheetTheme.showDragHandle,
    ),
    chipTheme: t.chipTheme.copyWith(
      shape: t.chipTheme.shape ?? RoundedRectangleBorder(borderRadius: BorderRadius.circular(r >= 12 ? 10 : r)),
      labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    navigationBarTheme: nav.copyWith(
      height: 70,
      elevation: 0,
      indicatorShape: nav.indicatorShape ?? const StadiumBorder(),
      labelTextStyle: nav.labelTextStyle ??
          WidgetStateProperty.resolveWith((s) => text.labelMedium?.copyWith(
                fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
                color: s.contains(WidgetState.selected) ? cs.onSurface : cs.onSurfaceVariant,
              )),
    ),
    listTileTheme: t.listTileTheme.copyWith(
      contentPadding: t.listTileTheme.contentPadding ?? const EdgeInsets.symmetric(horizontal: 16),
      titleTextStyle: t.listTileTheme.titleTextStyle ?? text.titleMedium?.copyWith(fontSize: 15.5, color: cs.onSurface),
    ),
    dividerTheme: t.dividerTheme.copyWith(space: t.dividerTheme.space ?? 24),
    sliderTheme: t.sliderTheme.copyWith(trackHeight: t.sliderTheme.trackHeight ?? 5),
  );
}
