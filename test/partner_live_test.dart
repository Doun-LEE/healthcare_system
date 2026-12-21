import 'package:fit_routine/core/store.dart';
import 'package:fit_routine/models/models.dart';
import 'package:fit_routine/services/partner.dart';
import 'package:fit_routine/state/app_state.dart';
import 'package:fit_routine/ui/partner_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('친구가 운동 중이면 오늘 루틴에 진행 상황(✓)이 보인다', (tester) async {
    final store = MemoryStore();
    await store.save(AppData(currentUserId: 'u', profiles: [UserProfile(id: 'u', name: '나', onboarded: true)]));
    final s = AppState(store);
    await tester.runAsync(s.load);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final pp = PartnerProfile(
      uid: 'f',
      name: '친구',
      profile: UserProfile(id: 'f', name: '친구'),
      available: const {},
      workingWeights: const {},
      planFocus: const {},
      planTitles: const {},
      plans: {
        dateKey(today): PartnerPlan(
          date: today,
          title: '하체',
          focus: const [MuscleGroup.legs],
          finished: false,
          estimatedMinutes: 60,
          exercises: const [
            PartnerExercise(exerciseId: 'bb_squat', sets: [
              PartnerSet(reps: 12, weight: 20, done: true),
              PartnerSet(reps: 10, weight: 25, done: false),
            ]),
          ],
        ),
      },
    );
    tester.view.physicalSize = const Size(400, 1600) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: s,
      child: MaterialApp(home: PartnerProfileScreen(partner: PartnerLink(uid: 'f', name: '친구'), preloaded: pp)),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.scrollUntilVisible(find.textContaining('운동 중 · 1/2세트'), 300);
    expect(find.textContaining('✓20kg×12'), findsOneWidget);
  });
}
