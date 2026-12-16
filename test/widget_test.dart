import 'package:flutter_test/flutter_test.dart';
import 'package:tangoproductions/core/format.dart';

void main() {
  test('Indian money format', () {
    expect(money(124500), '₹1,24,500');
    expect(money(999), '₹999');
    expect(money(2500), '₹2,500');
  });
}
