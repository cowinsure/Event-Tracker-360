import 'package:flutter_test/flutter_test.dart';
import 'package:sitelog/core/ui/common_widgets.dart';

void main() {
  test('temporary password matches the server rules', () {
    expect(temporaryPassword(''), isNull, reason: 'existing users need no password');
    expect(temporaryPassword(null), isNull);
    expect(temporaryPassword('abc12'), 'At least 8 characters');
    expect(temporaryPassword('12345678'), startsWith('Not only numbers'));
    expect(temporaryPassword('site-2026'), isNull);
  });
}
