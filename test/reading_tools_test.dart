import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:txt_viewer/model.dart';
import 'package:txt_viewer/platform.dart';
import 'package:txt_viewer/pagination.dart';
import 'package:txt_viewer/reading_tools.dart';
import 'package:txt_viewer/scroll_reader.dart';

class Memory extends ReaderPlatform {
  String? current, previous;
  int failures = 0;
  @override
  Future<String?> loadState() async => current;
  @override
  Future<String?> backupState() async => previous;
  @override
  Future<void> saveState(String s) async {
    if (failures > 0) {
      failures--;
      throw Exception('write');
    }
    current = s;
  }
}

void main() {
  test(
    'search crosses chunk boundaries in both directions and cancels',
    () async {
      final text = '${'a' * 65535}소설책${'나' * 65535}';
      expect(await findText(text, '소설책', 0, true, () => false), 65535);
      expect(
        await findText(text, '소설책', text.length, false, () => false),
        65535,
      );
      expect(await findText(text, '소설책', 0, true, () => true), isNull);
      expect(await findText(text, '소설책', 65535, false, () => false), isNull);
    },
  );
  test(
    'corrupt state falls back to backup, retries writes, retains annotations and controls',
    () async {
      final store = Memory();
      final model = LibraryModel(store);
      model.settings
        ..scroll = true
        ..awake = true
        ..taps = '왼손'
        ..brightness = .4;
      final b = Book('1', '소설', offset: 120)
        ..favorite = true
        ..finished = true;
      b.marks[52] = '저장';
      model.books.add(b);
      await model.save();
      store
        ..previous = store.current
        ..current = '{'
        ..failures = 2;
      final restored = LibraryModel(store);
      await restored.load();
      expect(restored.books.single.marks[52], '저장');
      expect(restored.settings.taps, '왼손');
      expect(restored.settings.scroll, isTrue);
      expect(store.current, store.previous);
      expect(restored.persistenceError, isNull);
      final backup = restored.exportRecords();
      b.marks.clear();
      model.books.add(Book('2', '소설'));
      expect(model.importRecords(backup), 1);
      expect(b.marks[52], '저장');
      expect(model.books.last.marks, isEmpty);
      expect(() => model.importRecords('{}'), throwsFormatException);
    },
  );
  testWidgets('add memo and jump to search result', (tester) async {
    final book = Book('1', '소설');
    int? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showModalBottomSheet<int>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) =>
                      ReadingTools(book: book, text: '첫 장 그리고 끝', save: () {}),
                );
              },
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '첫 장면');
    await tester.tap(find.text('현재 위치 책갈피 추가'));
    await tester.pumpAndSettle();
    expect(book.marks[0], '첫 장면');
    await tester.enterText(find.byType(TextField).first, '끝');
    await tester.tap(find.text('다음 결과'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('끝').last);
    await tester.pumpAndSettle();
    expect(result, 8);
  });
  testWidgets('scroll advances and restores text boundaries', (tester) async {
    final session = PageSession(
      text: '문단 테스트입니다.\n' * 300,
      size: const Size(300, 360),
      style: const TextStyle(fontSize: 18),
      spacing: 8,
    );
    int offset = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 360,
            child: ScrollReader(
              session: session,
              ink: Colors.black,
              onPosition: (v) {
                offset = v;
                session.seekOffset(v);
              },
            ),
          ),
        ),
      ),
    );
    await tester.drag(find.byType(ScrollReader), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(offset, greaterThan(0));
    await tester.drag(find.byType(ScrollReader), const Offset(0, 480));
    await tester.pumpAndSettle();
    expect(offset, 0);
    await tester.pumpWidget(const SizedBox());
    session.dispose();
  });
}
