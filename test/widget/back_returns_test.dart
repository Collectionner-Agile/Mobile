import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/recognition/application/scan_controller.dart';
import 'package:collectionner/features/recognition/domain/recognition_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Opening something from a screen and pressing Android's back button returns to that screen.
void main() {
  FakeBackend backend() {
    final mine = Fixtures.collectible(id: 8, name: 'Mi pieza guardada', ownerId: 1);
    return Fixtures.standardBackend()
      ..json('GET', '/api/v1/collectibles', [...Fixtures.catalogue(), mine])
      ..json('GET', '/api/v1/collectibles/8', mine)
      ..json('GET', '/api/v1/communities/2', Fixtures.community(id: 2, joined: true))
      ..json('GET', '/api/v1/communities/2/feed', <Object>[])
      ..json('GET', '/api/v1/communities/1/feed', [
        for (final (id, type, title) in [(1, 'collectible', 'Pieza del muro'), (7, 'auction', 'Subasta del muro')])
          {'id': id, 'title': title, 'description': 'x', 'itemType': type, 'communityId': 1, 'value': 10},
      ]);
  }

  String location(TestApp app) {
    final config = app.container.read(routerProvider).routerDelegate.currentConfiguration;
    final last = config.matches.last;
    return last is ImperativeRouteMatch ? last.matches.uri.toString() : config.uri.toString();
  }

  late bool exited;

  Future<TestApp> start(WidgetTester tester, String origin, {Map<String, Object> prefs = const {}}) async {
    exited = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exited = true;
      return null;
    });
    final app = await pumpApp(tester, backend: backend(), signedIn: true, size: const Size(412, 3200), prefs: prefs);
    final router = app.container.read(routerProvider);
    // Screens inside a tab are shown with go; the others sit on top of the home tab.
    final inTab = RegExp(r'^/(home|catalog(/item/\d+)?|scan|auctions(/\d+)?|communities(/\d+)?)$').hasMatch(origin);
    if (inTab) {
      router.go(origin);
    } else {
      router.push(origin);
    }
    await settle(tester);
    return app;
  }

  Future<void> openAndComeBack(WidgetTester tester, TestApp app, Finder target, {required String opens}) async {
    final origin = location(app);
    await tester.ensureVisible(target.first);
    await settle(tester);
    await tester.tap(target.first);
    await settle(tester, 20);
    expect(location(app), isNot(origin), reason: 'the tap opened something');
    expect(location(app), contains(opens));

    await tester.binding.handlePopRoute();
    await settle(tester, 20);

    expect(exited, isFalse, reason: 'back must not leave the app');
    expect(location(app), origin);
    expect(tester.takeException(), isNull);
  }

  Finder text(String value) => find.textContaining(value, findRichText: true);

  final cases = <String, ({String origin, Finder Function() target, String opens})>{
    'a bid in the activity list': (origin: Routes.activity, target: () => text('poke_vault'), opens: '/7'),
    'a piece in my profile': (origin: Routes.profile, target: () => text('Mi pieza guardada'), opens: '/8'),
    'a community in my profile': (origin: Routes.profile, target: () => text('Lego Builders Guild'), opens: '/2'),
    'a piece in my statistics': (origin: Routes.insights, target: () => text('Mi pieza guardada'), opens: '/8'),
    'a piece in a community': (origin: '/communities/1', target: () => text('Pieza del muro'), opens: '/1'),
    'an auction in a community': (origin: '/communities/1', target: () => text('Subasta del muro'), opens: '/7'),
    'the record of an auction': (origin: '/auctions/7', target: () => text('Ver ficha'), opens: 'item/4'),
    'the auction of a piece': (origin: '/catalog/item/4', target: () => text('Ver subasta'), opens: '/7'),
    'a community on the home screen': (origin: Routes.home, target: () => text('Lego Builders Guild'), opens: '/2'),
  };
  for (final entry in cases.entries) {
    testWidgets('back returns after opening ${entry.key}', (tester) async {
      final app = await start(tester, entry.value.origin);
      if (entry.value.origin == Routes.home) {
        // The home screen builds its sections as they scroll into view.
        await tester.scrollUntilVisible(entry.value.target(), 400, scrollable: find.byType(Scrollable).first);
        await settle(tester);
      }
      await openAndComeBack(tester, app, entry.value.target(), opens: entry.value.opens);
    });
  }

  testWidgets('back returns after opening a favorite', (tester) async {
    final app = await start(
      tester,
      Routes.favorites,
      prefs: const {
        'pref.favorites': ['2'],
      },
    );
    await openAndComeBack(tester, app, text('Charizard Holo'), opens: '/2');
  });

  testWidgets('back returns to the search results', (tester) async {
    final app = await start(tester, Routes.search);
    await tester.enterText(find.byType(TextField).first, 'Charizard');
    await settle(tester);
    await openAndComeBack(tester, app, text('Charizard Holo'), opens: '/2');
    expect(text('Charizard Holo'), findsWidgets);
  });

  testWidgets('back returns to the scan result', (tester) async {
    final app = await start(tester, Routes.scan);
    app.container.read(scanControllerProvider.notifier).state = ScanState(
      stage: ScanStage.done,
      result: RecognitionResult.fromJson(Fixtures.recognition()),
    );
    app.container.read(routerProvider).push(Routes.scanResult);
    await settle(tester);
    await openAndComeBack(tester, app, text('Ver subasta y pujar'), opens: '/7');
  });

  testWidgets('back from the introduction reopened in settings returns to settings', (tester) async {
    final app = await start(tester, Routes.settings);
    await openAndComeBack(tester, app, text('Ver la introducción'), opens: Routes.onboarding);
  });

  testWidgets('back from publishing, opened in "how it works", returns to it', (tester) async {
    final app = await start(tester, Routes.howItWorks);
    await tester.tap(find.text('Publicar').first);
    await settle(tester);
    await openAndComeBack(tester, app, text('Registrar pieza'), opens: Routes.publishCollectible);
  });
}
