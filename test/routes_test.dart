import 'package:fluro/fluro.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/route_handlers.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/import/import_batch.dart';

void main() {
  test('create account is a plain path: the email address travels as an argument, never in the URL', () {
    expect(Routes.createAccount, '/create_account');
    final router = FluroRouter();
    Routes.configureRoutes(router);
    final match = router.match('/create_account');
    expect(match, isNotNull);
    expect(match!.route.route, '/create_account');
    expect(match.parameters, isEmpty);
    // An address in the path no longer matches the route
    expect(router.match('/create_account/a@example.com')?.route.route, isNot('/create_account'));
  });

  group('import format route', () {
    late FluroRouter router;
    setUp(() {
      router = FluroRouter();
      Routes.configureRoutes(router);
    });

    Widget handle(String path) {
      final match = router.match(path)!;
      final handler = match.route.handler as Handler;
      return handler.handlerFunc(null, match.parameters)!;
    }

    test('every format id has a path that matches the route with that id', () {
      for (final id in ImportFormatId.values) {
        final path = Routes.importFormatPath(id);
        final match = router.match(path);
        expect(match, isNotNull, reason: path);
        expect(match!.route.route, Routes.importFormat);
        expect(match.parameters['format'], [id.key]);
        expect(ImportFormatId.fromKey(match.parameters['format']!.first), id);
      }
    });

    test('the paths use the documented ids', () {
      expect(Routes.importFormatPath(ImportFormatId.csv), '/import/csv');
      expect(router.match('/import/1password')?.route.route, Routes.importFormat);
      expect(Routes.importFormatPath(ImportFormatId.onepassword), '/import/1password');
    });

    test('an unknown format id is handled like an unknown route', () {
      final match = router.match('/import/unknown');
      expect(match?.route.route, Routes.importFormat);
      final shown = handle('/import/unknown');
      final notFound = routeNotFoundWidget();
      expect(shown, isA<Text>());
      expect((shown as Text).data, (notFound as Text).data);
    });

    test('a known format id does not get the not-found widget', () {
      // The screen itself is wrapped by _page on desktop and web, so only check that it is not the not-found text
      final shown = handle('/import/csv');
      expect(shown is Text, isFalse);
    });
  });
}
