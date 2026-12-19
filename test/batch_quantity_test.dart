import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/batch_quantity.dart';

void main() {
  group('BatchQuantity', () {
    test('steps up and down', () {
      expect(BatchQuantity.step(1, 1), 2);
      expect(BatchQuantity.step(5, -1), 4);
    });

    test('never goes below one or above the maximum', () {
      expect(BatchQuantity.step(1, -1), 1);
      expect(BatchQuantity.step(BatchQuantity.max, 1), BatchQuantity.max);
    });

    test('adds up the total', () {
      expect(BatchQuantity.total([1, 3, 2]), 6);
      expect(BatchQuantity.total(const []), 0);
    });
  });
}
