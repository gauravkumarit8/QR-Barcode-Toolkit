/// Quantity per code in batch scanning, for counting stock: a code scanned
/// once is listed once, and the person raises its quantity with the + button
/// (the camera cannot tell "the same code again" from "the same frame again").
class BatchQuantity {
  static const min = 1;
  static const max = 9999;

  /// [current] moved by [delta], kept between [min] and [max].
  static int step(int current, int delta) => (current + delta).clamp(min, max).toInt();

  /// The total number of items over all entries.
  static int total(Iterable<int> quantities) => quantities.fold(0, (a, b) => a + b);
}
