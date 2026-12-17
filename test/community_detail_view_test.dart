import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ridewise/services/local_account_service.dart';
import 'package:ridewise/services/account_repository.dart';
import 'package:ridewise/widgets/home/community_detail_view.dart';
import 'package:ridewise/widgets/home/discover_communities_view.dart';

void main() {
  testWidgets('CommunityDetailView renders community details, posts feed, and notification sheet',
      (WidgetTester tester) async {
    // Set a larger surface size to avoid hit-test issues with deep modal sheets
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    bool backPressed = false;

    final community = CommunityModel(
      id: 'fixie_riders',
      name: 'c/FixieRiders',
      description:
          'A home for fixed-gear riders to swap builds, share routes, and plan weekend rides together.',
      category: 'Cycling & Fits',
      topics: ['Fixie', 'FixedGear'],
      stats: '18.5k weekly visitors',
      avatarText: 'FR',
      avatarBgColor: const Color(0xFF2E6B52),
      isJoined: true,
      type: 'Public',
      isMature: true,
    );

    await tester.pumpWidget(
      Provider<AccountRepository>.value(
        value: LocalAccountService(),
        child: MaterialApp(
          home: Scaffold(
            body: CommunityDetailView(
              community: community,
              onBack: () => backPressed = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Title and tags
    expect(find.text('c/FixieRiders'), findsOneWidget);
    expect(find.text('Public'), findsOneWidget);
    expect(find.text('#Fixie'), findsOneWidget);
    expect(find.text('#FixedGear'), findsOneWidget);

    // Metrics cards
    expect(find.text('2.4k'), findsOneWidget);
    expect(find.text('Riders'), findsOneWidget);
    expect(find.text('126'), findsOneWidget);
    expect(find.text('Online now'), findsOneWidget);

    // Filter tabs
    expect(find.text('Hot'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Top'), findsOneWidget);

    // Filter tabs - CommunityDetailView posts feed or empty state
    expect(find.text('+ New post'), findsNothing);

    // Notification bell icon & bottom sheet
    final bellFinder = find.byIcon(Icons.notifications_outlined);
    expect(bellFinder, findsOneWidget);

    await tester.tap(bellFinder);
    await tester.pumpAndSettle();

    // Verify notification sheet options
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Mute'), findsOneWidget);
    expect(find.text('All new posts'), findsOneWidget);
    expect(find.text('Popular posts'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);

    // Close bottom sheet
    await tester.tapAt(const Offset(10, 10)); // Tap outside
    await tester.pumpAndSettle();

    // Open More Options and check Privacy & Rules
    final moreOptionsFinder = find.byIcon(Icons.more_vert_rounded);
    expect(moreOptionsFinder, findsOneWidget);

    await tester.tap(moreOptionsFinder);
    await tester.pumpAndSettle();

    expect(find.text('Community Info'), findsOneWidget);
    await tester.tap(find.text('Community Info'));
    await tester.pumpAndSettle();

    expect(find.text('Privacy & Rules'), findsOneWidget);
    await tester.tap(find.text('Privacy & Rules'));
    await tester.pumpAndSettle();

    // Verify Privacy & Rules content
    expect(find.text('Privacy Type'), findsOneWidget);
    expect(find.text('Public'), findsAtLeast(2)); // One in tags, one in privacy type
    expect(find.text('Anyone can view, post, and comment in this community.'), findsOneWidget);
    expect(find.text('Community Rules'), findsOneWidget);
    expect(find.text('Be respectful'), findsOneWidget);
    
    // Verify 18+ warning because isMature: true
    expect(find.text('This community is marked as 18+. Adult content may be present.'), findsOneWidget);
  });
}
