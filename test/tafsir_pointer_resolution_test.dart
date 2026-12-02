import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/helpers/tafsir_helper.dart';

/// P2-11 (Rules 6 + 18): a cached ayah entry that is itself a raw
/// `surah:ayah` pointer must resolve to the target's text instead of
/// rendering as empty text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory documents;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('tafsir_pointer_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return documents.path;
          }
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (await documents.exists()) await documents.delete(recursive: true);
  });

  test('raw pointer in cache resolves to the target ayah text', () {
    TafsirHelper.seedCacheForTest('ptr_book', 1, {1: '2:3'});
    TafsirHelper.seedCacheForTest('ptr_book', 2, {3: 'Target text'});
    expect(
      TafsirHelper.getVerseTafsir(1, 1, bookId: 'ptr_book'),
      'Target text',
    );
  });

  test('chained pointers resolve to the final text', () {
    TafsirHelper.seedCacheForTest('ptr_chain', 1, {1: '2:3'});
    TafsirHelper.seedCacheForTest('ptr_chain', 2, {3: '3:1'});
    TafsirHelper.seedCacheForTest('ptr_chain', 3, {1: 'Deep text'});
    expect(
      TafsirHelper.getVerseTafsir(1, 1, bookId: 'ptr_chain'),
      'Deep text',
    );
  });

  test('pointer cycle resolves to empty instead of looping', () {
    TafsirHelper.seedCacheForTest('ptr_cycle', 1, {1: '1:1'});
    expect(TafsirHelper.getVerseTafsir(1, 1, bookId: 'ptr_cycle'), isEmpty);
  });

  test('pointer to an unloaded surah returns empty and schedules a load',
      () async {
    TafsirHelper.seedCacheForTest('ptr_missing', 1, {1: '2:3'});
    expect(TafsirHelper.getVerseTafsir(1, 1, bookId: 'ptr_missing'), isEmpty);
    // Let the fire-and-forget loadSurahTafsir run: with no .complete
    // file it must finish quietly without throwing.
    await Future.delayed(const Duration(milliseconds: 100));
  });

  test('plain text is returned unchanged', () {
    TafsirHelper.seedCacheForTest('ptr_plain', 1, {1: 'Some tafsir text'});
    expect(
      TafsirHelper.getVerseTafsir(1, 1, bookId: 'ptr_plain'),
      'Some tafsir text',
    );
  });
}
