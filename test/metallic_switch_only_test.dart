import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only the bright metallic switch style exists in lib', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity
          .readAsLinesSync()
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');
      if (RegExp(r'(?<![A-Za-z])SwitchListTile\s*\(').hasMatch(source) ||
          RegExp(r'(?<![A-Za-z])Switch(\.adaptive)?\s*\(').hasMatch(source)) {
        offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty, reason: 'Use MetallicSwitch everywhere');
  });
}
