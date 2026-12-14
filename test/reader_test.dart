import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:txt_viewer/main.dart';
import 'package:txt_viewer/model.dart';
import 'package:txt_viewer/platform.dart';
import 'package:txt_viewer/page_jump_dialog.dart';
import 'package:txt_viewer/pagination.dart' show LinePagePainter;

class FakePlatform extends ReaderPlatform {
  String? state;
  String text = List.filled(150, '한글과 English 소설의 한 문단입니다.\n').join();
  @override
  Future<String?> loadState() async => state;
  @override
  Future<void> saveState(String value) async {
    state = value;
  }

  @override
  Future<void> setReading(bool enabled) async {}
  @override
  Future<String> readBook(String id) async => text;
  @override
  Future<Map<String, dynamic>?> pickBook() async => {
    'id': 'test-book',
    'name': '이야기.txt',
    'text': text,
  };
}

void main() {
  test('midnight library uses blue surfaces, controls and progress', () {
    final ui = paperTheme(const Color(0xff17212d), true, 'Jua');
    for (final c in [
      ui.colorScheme.surfaceContainerLow,
      ui.navigationBarTheme.backgroundColor!,
      ui.navigationBarTheme.indicatorColor!,
      ui.floatingActionButtonTheme.backgroundColor!,
      ui.progressIndicatorTheme.color!,
      ui.progressIndicatorTheme.linearTrackColor!,
    ]) {
      expect(c.b, greaterThan(c.g));
      expect(c.g, greaterThan(c.r));
    }
    expect(
      ui.colorScheme.primary,
      isNot(
        paperTheme(const Color(0xff1b2a22), true, 'Jua').colorScheme.primary,
      ),
    );
  });
  test(
    'removed font falls back for current and saved settings without losing records',
    () async {
      final platform = FakePlatform();
      final old = LibraryModel(platform);
      old.settings
        ..font = 'MemomentKkukkukk'
        ..theme = ReaderTheme.midnight;
      old.savedSettings = ReadingSettings()..font = old.settings.font;
      old.books.add(Book('a', '소설.txt', offset: 123)..marks[42] = '메모');
      await old.save();
      final model = LibraryModel(platform);
      await model.load();
      expect(model.settings.font, 'RIDIBatang');
      expect(model.savedSettings!.font, 'RIDIBatang');
      expect(model.settings.theme, ReaderTheme.midnight);
      expect(model.books.single.offset, 123);
      expect(model.books.single.marks[42], '메모');
      expect(model.exportRecords(), isNot(contains(old.settings.font)));
    },
  );
  testWidgets('settings offer exactly five bundled fonts', (tester) async {
    final model = LibraryModel(FakePlatform());
    await tester.pumpWidget(ReaderApp(model: model));
    await tester.tap(find.byTooltip('목록에서 읽기 설정'));
    await tester.pumpAndSettle();
    final field = tester.widget<DropdownButton<String>>(
      find.descendant(
        of: find.byType(DropdownButtonFormField<String>),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(field.items!.map((item) => item.value), [
      'RIDIBatang',
      'MaruBuri',
      'GowunDodum',
      'Jua',
      'Pretendard',
    ]);
  });
  test('all preset inks and UI outlines meet minimum contrast', () {
    final settings = ReadingSettings();
    for (final theme in ReaderTheme.values) {
      for (final brightness in Brightness.values) {
        final pair = settings.colors(theme, brightness);
        expect(contrastRatio(pair), greaterThanOrEqualTo(7));
        final ui = paperTheme(
          pair.page,
          pair.page.computeLuminance() < pair.ink.computeLuminance(),
          settings.font,
        ).colorScheme;
        expect(
          contrastRatio((page: pair.page, ink: ui.outline)),
          greaterThanOrEqualTo(3),
        );
        expect(
          contrastRatio((page: pair.page, ink: ui.onSurfaceVariant)),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });
  testWidgets('custom colors validate, preview and survive restart', (
    tester,
  ) async {
    final platform = FakePlatform();
    final model = LibraryModel(platform);
    await tester.pumpWidget(ReaderApp(model: model));
    await tester.tap(find.byTooltip('목록에서 읽기 설정'));
    await tester.pumpAndSettle();
    for (final label in ['세이지', '미드나잇', '페이퍼']) {
      expect(find.text(label), findsOneWidget);
    }
    final edit = find.text('사용자 색상 편집');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    for (final hex in ['ZZZ', '#333333']) {
      await tester.enterText(fields.first, hex);
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    }
    await tester.enterText(fields.first, '#112233');
    await tester.enterText(fields.last, 'FFFFFF');
    await tester.pumpAndSettle();
    expect(find.text('고요한 밤, 책을 펼쳤다.'), findsOneWidget);
    await tester.tap(find.text('적용'));
    await tester.pumpAndSettle();
    final restored = LibraryModel(platform);
    await restored.load();
    expect(restored.settings.theme, ReaderTheme.custom);
    expect(restored.settings.custom, (
      page: const Color(0xff112233),
      ink: Colors.white,
    ));
  });
  testWidgets('library settings apply and persist without opening a book', (
    tester,
  ) async {
    final platform = FakePlatform();
    final model = LibraryModel(platform);
    await tester.pumpWidget(ReaderApp(model: model));
    await tester.tap(find.byTooltip('목록에서 읽기 설정'));
    await tester.pumpAndSettle();
    expect(find.text('서재로 돌아가기'), findsNothing);
    final dropdown = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('고운 돋움').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('설정 닫기'));
    await tester.tap(find.byTooltip('설정 닫기'));
    await tester.pumpAndSettle();
    final list = tester.element(find.text('첫 번째 이야기를 추가해 보세요'));
    expect(Theme.of(list).textTheme.bodyMedium?.fontFamily, 'GowunDodum');
    final restored = LibraryModel(platform);
    await restored.load();
    expect(restored.settings.font, 'GowunDodum');
  });

  test('settings and reading offset survive a new model', () async {
    final platform = FakePlatform();
    final original = LibraryModel(platform);
    original.books.add(Book('book', '이야기.txt', offset: 123));
    original.settings.theme = ReaderTheme.black;
    original.settings.font = 'GowunDodum';
    original.settings.paragraphSpace = 24;
    await original.save();
    final restored = LibraryModel(platform);
    await restored.load();
    expect(restored.books.single.offset, 123);
    expect(restored.settings.font, 'GowunDodum');
    expect(restored.settings.theme, ReaderTheme.black);
    expect(restored.settings.paragraphSpace, 24);
    expect(jsonDecode(platform.state!)['books'], hasLength(1));
  });
  testWidgets(
    'numeric reading settings apply, preserve position and persist with keyboard open',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final platform = FakePlatform();
      final model = LibraryModel(platform);
      model.books.add(Book('numeric', '숫자 설정.txt', offset: 200));
      await tester.pumpWidget(ReaderApp(model: model));
      await tester.tap(find.text('숫자 설정.txt'));
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (find.byTooltip('읽기 설정').evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty)
          break;
      }
      final anchor = model.books.single.offset;
      await tester.tap(find.byTooltip('읽기 설정'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      for (var i = 0; i < 3; i++) {
        await tester.ensureVisible(fields.at(i));
        await tester.enterText(fields.at(i), ['25.5', '1.85', '0'][i]);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(model.settings.fontSize, 25.5);
      expect(model.settings.lineHeight, 1.85);
      expect(model.settings.paragraphSpace, 0);
      expect(model.books.single.offset, anchor);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('설정 닫기'));
      await tester.tap(find.byTooltip('설정 닫기'));
      await tester.pumpAndSettle();
      final restored = LibraryModel(platform);
      await restored.load();
      expect(restored.settings.fontSize, 25.5);
      expect(restored.settings.lineHeight, 1.85);
      expect(restored.settings.paragraphSpace, 0);
      expect(restored.books.single.offset, anchor);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
  testWidgets('import, next page, volume previous, and return to library', (
    tester,
  ) async {
    final model = LibraryModel(FakePlatform());
    await tester.pumpWidget(ReaderApp(model: model));
    expect(find.text('첫 번째 이야기를 추가해 보세요'), findsOneWidget);
    await tester.tap(find.text('TXT 불러오기'));
    // Pagination yields while loading bundled fonts and measuring long text.
    for (var i = 0; i < 80; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 30));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.byTooltip('다음 페이지').evaluate().isNotEmpty)
        break;
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('파일을 여는 중…', skipOffstage: false), findsNothing);
    await tester.tap(find.byTooltip('다음 페이지'));
    await tester.pump();
    expect(model.books.single.offset, greaterThan(0));
    final message = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('volume', 'previous'),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'txt_viewer/storage',
      message,
      (_) {},
    );
    await tester.pump();
    expect(model.books.single.offset, 0);
    await tester.tap(find.byTooltip('읽기 설정'));
    await tester.pumpAndSettle();
    expect(find.text('AMOLED 블랙'), findsOneWidget);
    await tester.ensureVisible(find.text('AMOLED 블랙'));
    await tester.tap(find.text('AMOLED 블랙'));
    await tester.pumpAndSettle();
    expect(model.settings.theme, ReaderTheme.black);
    await tester.ensureVisible(find.text('서재로 돌아가기'));
    await tester.tap(find.text('서재로 돌아가기'));
    await tester.pumpAndSettle();
    expect(find.text('이야기.txt'), findsOneWidget);
  });
  testWidgets('each reading theme paints its own page colour', (tester) async {
    final model = LibraryModel(FakePlatform());
    await tester.pumpWidget(ReaderApp(model: model));
    for (final entry in {
      ReaderTheme.light: const Color(0xFFF8F4EA),
      ReaderTheme.sepia: const Color(0xFFF1E7D0),
      ReaderTheme.dark: const Color(0xFF1E1E1E),
      ReaderTheme.green: const Color(0xFF1B2A22),
      ReaderTheme.black: Colors.black,
    }.entries) {
      model.settings.theme = entry.key;
      model.changed();
      await tester.pumpAndSettle();
      final theme = Theme.of(tester.element(find.byType(Scaffold)));
      expect(
        theme.scaffoldBackgroundColor,
        entry.value,
        reason: '${entry.key}',
      );
    }
  });
  test('the last read page survives a new model', () async {
    final platform = FakePlatform();
    final original = LibraryModel(platform);
    original.books.add(
      Book('paged', '쪽수.txt', offset: 900)
        ..page = 3
        ..pages = 40,
    );
    original.books.add(Book('unknown', '모름.txt'));
    await original.save();
    final restored = LibraryModel(platform);
    await restored.load();
    expect(restored.books.first.page, 3);
    expect(restored.books.first.pages, 40);
    expect(restored.books.last.page, isNull);
  });
  testWidgets(
    'single taps turn pages even with a disabled setting from an older version',
    (tester) async {
      final platform = FakePlatform();
      final model = LibraryModel(platform)
        ..settings = ReadingSettings.fromJson({'tapTurns': false});
      final book = Book('tap-book', '탭 넘김.txt');
      model.books.add(book);
      await tester.pumpWidget(ReaderApp(model: model));
      expect(find.text('새로운 이야기'), findsOneWidget);
      await tester.tap(find.text(book.name));
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (book.pages != null) break;
      }
      expect(book.page, 1);
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.dragFrom(
        Offset(size.width / 2, size.height * .75),
        Offset(0, -size.height / 2),
      );
      await tester.pump();
      expect(book.page, 1);
      // Tap immediately below and above the midpoint on both sides.
      await tester.tapAt(Offset(size.width * .25, size.height / 2 + 1));
      await tester.pump();
      expect(find.text('서재로 돌아가기'), findsNothing);
      expect(book.page, 2);
      await tester.tapAt(Offset(size.width * .75, size.height / 2 + 1));
      await tester.pump();
      expect(book.page, 3);
      await tester.tapAt(Offset(size.width * .75, size.height / 2 - 1));
      await tester.pump();
      expect(book.page, 2);
      await tester.tap(find.byTooltip('읽기 설정'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('서재로 돌아가기'));
      await tester.tap(find.text('서재로 돌아가기'));
      await tester.pumpAndSettle();
      expect(find.text('2쪽 / ${book.pages}쪽'), findsOneWidget);
    },
  );
  testWidgets(
    'long-book resume opens immediately and reflow preserves its anchor',
    (tester) async {
      final platform = FakePlatform()
        ..text = List.filled(
          10000,
          '한글 소설의 문장입니다. Reading a novel offline.\n다음 문단을 읽습니다.\n\n',
        ).join();
      final model = LibraryModel(platform);
      final book = Book('long-book', '긴 소설.txt', offset: 500000);
      model.books.add(book);
      await tester.pumpWidget(ReaderApp(model: model));
      await tester.tap(find.text('긴 소설.txt'));
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (find.byTooltip('읽기 설정').evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty)
          break;
      }
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(book.offset, 500000);
      expect(find.textContaining('%'), findsOneWidget);
      await tester.tap(find.byTooltip('이전 페이지'));
      await tester.pump();
      expect(book.offset, lessThan(500000));
      await tester.tap(find.byTooltip('다음 페이지'));
      await tester.pump();
      expect(book.offset, 500000);
      await tester.tap(find.byTooltip('읽기 설정'));
      await tester.pumpAndSettle();
      tester.widget<Slider>(find.byType(Slider).first).onChanged!(30);
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byType(DropdownButtonFormField<String>),
          )
          .onChanged!('MaruBuri');
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
      }
      await tester.tap(find.byTooltip('설정 닫기'));
      await tester.pumpAndSettle();
      expect(book.offset, 500000);
      expect(model.settings.fontSize, 30);
      expect(model.settings.font, 'MaruBuri');
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final route = ModalRoute.of(tester.element(find.byTooltip('읽기 설정')));
      expect(route?.allowSnapshotting, isFalse);
      expect(route?.reverseTransitionDuration, Duration.zero);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byTooltip('읽기 설정'), findsNothing);
      final libraryText = tester.element(find.text('긴 소설.txt'));
      expect(
        Theme.of(libraryText).textTheme.bodyMedium?.fontFamily,
        'MaruBuri',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
  testWidgets(
    'page jump with the keyboard visible updates and persists reading position',
    (tester) async {
      addTearDown(tester.view.resetViewInsets);
      final platform = FakePlatform()
        ..text = List.filled(3000, '한글 소설의 문장입니다. 다음 문단을 읽습니다.\n').join();
      final model = LibraryModel(platform);
      final book = Book('jump-book', '이동할 책.txt');
      model.books.add(book);
      await tester.pumpWidget(ReaderApp(model: model));
      await tester.tap(find.text(book.name));
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (find.byTooltip('페이지 이동').evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty)
          break;
      }
      await tester.tap(find.byTooltip('페이지 이동'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '50');
      await tester.pump();
      await tester.ensureVisible(find.text('위치로 이동'));
      await tester.tap(find.text('위치로 이동'));
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(book.offset, (platform.text.length / 2).floor());
      await model.save();
      final restored = LibraryModel(platform);
      await restored.load();
      expect(restored.books.single.offset, book.offset);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
  for (final mode in ['쪽 번호', '진행률', '취소', '회전']) {
    testWidgets('page jump $mode survives keyboard system bar changes', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetPadding);
      final platform = FakePlatform();
      final model = LibraryModel(platform);
      final book = Book('jump-bars', '키보드 이동.txt');
      model.books.add(book);
      await tester.pumpWidget(ReaderApp(model: model));
      await tester.tap(find.text(book.name));
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 30));
        if (find.byTooltip('페이지 이동').evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty)
          break;
      }
      await tester.tap(find.byTooltip('페이지 이동'));
      await tester.pumpAndSettle();
      final active = tester
          .widget<PageJumpDialog>(find.byType(PageJumpDialog))
          .session;
      final expectedPage = await active.locatePage(2);
      final numeric = mode == '쪽 번호' || mode == '회전';
      final expected = numeric
          ? expectedPage!.range.start
          : mode == '진행률'
          ? platform.text.length ~/ 2
          : book.offset;
      // Android may reveal the status/navigation bars when the IME opens.
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.padding = const FakeViewPadding(top: 24);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      if (mode == '회전') {
        tester.view.physicalSize = const Size(720, 480);
        tester.view.resetViewInsets();
      }
      await tester.pumpAndSettle();
      expect(
        active.lineLayout.closed,
        isFalse,
        reason:
            'System insets must not invalidate the dialog pagination session',
      );
      if (mode == '취소') {
        await tester.ensureVisible(find.text('취소'));
        await tester.tap(find.text('취소'));
      } else {
        await tester.ensureVisible(find.byType(TextField).at(numeric ? 1 : 0));
        await tester.enterText(
          find.byType(TextField).at(numeric ? 1 : 0),
          numeric ? '2' : '50',
        );
        await tester.ensureVisible(find.text(numeric ? '쪽으로 이동' : '위치로 이동'));
        await tester.tap(find.text(numeric ? '쪽으로 이동' : '위치로 이동'));
      }
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      tester.view.resetViewPadding();
      tester.view.resetPadding();
      await tester.pumpAndSettle();
      expect(book.offset, expected);
      expect(find.textContaining('화면 크기가 바뀌었습니다'), findsNothing);
      expect(tester.takeException(), isNull);
      if (mode == '회전') {
        final paint = tester.widget<CustomPaint>(
          find.byWidgetPredicate(
            (widget) =>
                widget is CustomPaint && widget.painter is LinePagePainter,
          ),
        );
        expect(
          (paint.painter! as LinePagePainter).layout.size,
          const Size(672, 396),
        );
      }
      await model.save();
      final restored = LibraryModel(platform);
      await restored.load();
      expect(restored.books.single.offset, expected);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
