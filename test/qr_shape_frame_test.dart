import 'package:flutter_test/flutter_test.dart';
import 'package:qr_barcode_toolkit/utils/qr_style.dart';

void main() {
  const fg = QrStyleRules.defaultForeground;
  const bg = QrStyleRules.defaultBackground;

  test('plain black on white is the default', () {
    expect(
      QrStyleRules.isDefault(foreground: fg, background: bg, rounded: false, hasLogo: false),
      isTrue,
    );
  });

  test('rounded corners alone make the code styled', () {
    expect(
      QrStyleRules.isDefault(
        foreground: fg,
        background: bg,
        rounded: false,
        roundedCorners: true,
        hasLogo: false,
      ),
      isFalse,
    );
  });

  test('a frame alone makes the code styled', () {
    expect(
      QrStyleRules.isDefault(
        foreground: fg,
        background: bg,
        rounded: false,
        framed: true,
        hasLogo: false,
      ),
      isFalse,
    );
  });

  test('rounded dots, a logo or a colour still make it styled', () {
    expect(QrStyleRules.isDefault(foreground: fg, background: bg, rounded: true, hasLogo: false), isFalse);
    expect(QrStyleRules.isDefault(foreground: fg, background: bg, rounded: false, hasLogo: true), isFalse);
    expect(QrStyleRules.isDefault(foreground: 0xFF0B2A6B, background: bg, rounded: false, hasLogo: false), isFalse);
  });

  test('every offered colour pair is still scannable', () {
    for (final f in QrStyleRules.foregrounds) {
      for (final b in QrStyleRules.backgrounds) {
        expect(QrStyleRules.isScannable(f.argb, b.argb), isTrue, reason: '${f.name} on ${b.name}');
      }
    }
  });
}
