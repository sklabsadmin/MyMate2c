import 'package:flutter_test/flutter_test.dart';
import 'package:mythos_live/src/core/routing/deep_link.dart';

void main() {
  group('deepLinkRedirect', () {
    test('folds the scheme link host into the path', () {
      expect(deepLinkRedirect(Uri.parse('mythoslive://c/zeus')), '/c/zeus');
    });

    test('keeps the query, so starter questions survive', () {
      expect(
        deepLinkRedirect(Uri.parse('mythoslive://c/ada?initialMessage=hi')),
        '/c/ada?initialMessage=hi',
      );
    });

    test('a bare host is a screen of its own', () {
      expect(
        deepLinkRedirect(Uri.parse('mythoslive://dashboard')),
        '/dashboard',
      );
      expect(
        deepLinkRedirect(Uri.parse('mythoslive://dashboard/')),
        '/dashboard',
      );
    });

    test('leaves https links and plain paths alone', () {
      expect(
        deepLinkRedirect(Uri.parse('https://chat.deeploveechoes.com/c/zeus')),
        isNull,
      );
      expect(deepLinkRedirect(Uri.parse('/c/zeus')), isNull);
      expect(deepLinkRedirect(Uri.parse('mythoslive:///c/zeus')), isNull);
    });
  });
}
