import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'model.dart';
import 'platform.dart';
import 'reader.dart';
import 'reading_settings_sheet.dart';
import 'folder_models.dart';
import 'folder_screen.dart';
import 'confirmation.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final entry in {
      '배민 주아체': 'assets/fonts/Jua-OFL.txt',
      '프리텐다드': 'assets/fonts/Pretendard-LICENSE.txt',
      '리디바탕': 'assets/fonts/RIDI-LICENSE.md',
      '마루 부리': 'assets/fonts/MaruBuri-OFL.txt',
      '고운 돋움': 'assets/fonts/GowunDodum-OFL.txt',
    }.entries) {
      yield LicenseEntryWithLineBreaks([
        entry.key,
      ], await rootBundle.loadString(entry.value));
    }
  });
  final model = LibraryModel(ReaderPlatform());
  String? error;
  try {
    await model.load();
  } catch (_) {
    error = '저장된 서재를 읽지 못했습니다. 앱을 다시 시작해 주세요.';
  }
  runApp(ReaderApp(model: model, startupError: error));
}

class ReaderApp extends StatelessWidget {
  final LibraryModel model;
  final String? startupError;
  const ReaderApp({super.key, required this.model, this.startupError});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final settings = model.settings;
      final system = settings.theme == ReaderTheme.system;
      final chosen = settings.colors(settings.theme, Brightness.light);
      final dark =
          chosen.page.computeLuminance() < chosen.ink.computeLuminance();
      // Keep library controls legible even with a mid-tone custom reading page.
      final base = settings.theme == ReaderTheme.custom
          ? Color.lerp(chosen.page, dark ? Colors.black : Colors.white, .68)!
          : chosen.page;
      return MaterialApp(
        title: '고요 · TXT 리더',
        debugShowCheckedModeBanner: false,
        themeMode: system
            ? ThemeMode.system
            : dark
            ? ThemeMode.dark
            : ThemeMode.light,
        theme: paperTheme(
          dark ? const Color(0xfff8f4ea) : base,
          false,
          settings.font,
        ),
        darkTheme: paperTheme(
          !dark ? const Color(0xff1e1e1e) : base,
          true,
          settings.font,
        ),
        home: LibraryScreen(model: model, startupError: startupError),
      );
    },
  );
}

ThemeData paperTheme(Color page, bool dark, String font) {
  // Accents follow the page hue. Use tonal surfaces for navigation and progress tracks too.
  final primary = switch (page.toARGB32()) {
    0xff17212d => const Color(0xffa4c9ee),
    0xff1b2a22 => const Color(0xffa3c9ac),
    0xff1e1e1e => const Color(0xffd7c9b6),
    0xff000000 => const Color(0xffcecece),
    0xfff1e7d0 => const Color(0xff73502d),
    0xfff8f4ea => const Color(0xff70573c),
    0xffe3ebdd => const Color(0xff405f48),
    0xfff2f2f0 => const Color(0xff505257),
    _ => Color.lerp(page, dark ? Colors.white : Colors.black, .73)!,
  };
  final ink = Color.lerp(
    page,
    dark ? Colors.white : Colors.black,
    dark ? .80 : .82,
  )!;
  final card = Color.lerp(
    page,
    dark ? primary : Colors.white,
    dark ? .095 : .48,
  )!;
  final selected = Color.lerp(page, primary, dark ? .21 : .13)!;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: primary,
        brightness: dark ? Brightness.dark : Brightness.light,
      ).copyWith(
        primary: primary,
        onPrimary: dark ? page : Colors.white,
        surface: page,
        onSurface: ink,
        surfaceContainerLowest: page,
        surfaceContainerHighest: Color.lerp(page, primary, .12),
        surfaceContainerLow: card,
        surfaceContainer: card,
        surfaceContainerHigh: card,
        onSurfaceVariant: Color.lerp(page, ink, .80),
        secondaryContainer: selected,
        onSecondaryContainer: primary,
        outline: Color.lerp(page, ink, .62),
        error: dark ? const Color(0xffffb4ab) : const Color(0xffad403b),
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: page,
    fontFamily: font,
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: scheme.onPrimary,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: primary,
      linearTrackColor: selected,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      indicatorColor: selected,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: primary,
      thumbColor: primary,
    ),
    useMaterial3: true,
  );
}

class LibraryScreen extends StatefulWidget {
  final LibraryModel model;
  final String? startupError;
  const LibraryScreen({super.key, required this.model, this.startupError});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  bool busy = false;
  int tab = 0;
  String? error;
  final search = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  String filter = '전체';
  Future<void> records(bool export) async {
    if (!export &&
        !await confirmAction(
          context,
          title: '독서 기록을 복원할까요?',
          message: '설정과 같은 문서 ID의 독서 기록 및 책갈피를 덮어씁니다. TXT는 먼저 불러와 주세요.',
          confirmLabel: '가져오기',
        ))
      return;
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.model.platform.records(
        export ? widget.model.exportRecords() : null,
      );
      if (data == null || !mounted) return;
      final message = export
          ? '설정과 독서 기록을 내보냈습니다. TXT 본문은 제외됩니다.'
          : '설정과 책 ${widget.model.importRecords(data)}권의 기록을 복원했습니다.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (mounted)
        setState(() => error = '기록 파일을 처리하지 못했습니다. 파일과 접근 권한을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> manage(Book book, String action) async {
    switch (action) {
      case '즐겨찾기':
        book.favorite = !book.favorite;
      case '완독':
        book.finished = !book.finished;
      case '복원':
        book.hidden = false;
      case '사본 삭제':
        if (!await confirmAction(
              context,
              title: '앱 사본을 삭제할까요?',
              message:
                  '${book.name}\n앱에 저장된 사본과 독서 기록, 책갈피를 삭제합니다. 기기 원본은 유지됩니다.',
              confirmLabel: '사본 삭제',
              destructive: true,
            ) ||
            !mounted)
          return;
        setState(() {
          busy = true;
          error = null;
        });
        try {
          await widget.model.platform.removeCopy(book.id);
          widget.model.books.remove(book);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('앱 사본과 독서 기록을 삭제했습니다.')),
            );
          }
        } catch (_) {
          if (mounted) setState(() => error = '앱 사본 삭제에 실패했습니다.');
          return;
        } finally {
          if (mounted) setState(() => busy = false);
        }
    }
    widget.model.changed();
  }

  Future<Map<String, dynamic>?> manualImport() async {
    final platform = widget.model.platform;
    final name = await platform.selectPreview();
    if (name == null || !mounted) return null;
    String encoding = 'UTF-8';
    var preview = platform.preview(encoding);
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          scrollable: true,
          title: Text(name),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<String>(
                value: encoding,
                items: [
                  for (final c in ['UTF-8', 'MS949', 'UTF-16LE', 'UTF-16BE'])
                    DropdownMenuItem(
                      value: c,
                      child: Text(c == 'MS949' ? 'CP949' : c),
                    ),
                ],
                onChanged: (v) {
                  if (v != null)
                    refresh(() {
                      encoding = v;
                      preview = platform.preview(v);
                    });
                },
              ),
              FutureBuilder<String?>(
                key: ValueKey(encoding),
                future: preview,
                builder: (context, snap) => Text(
                  snap.data ??
                      (snap.hasError
                          ? '변환할 수 없습니다. 다른 인코딩을 선택하세요.'
                          : '불러오는 중…'),
                  maxLines: 10,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, encoding),
              child: const Text('불러오기'),
            ),
          ],
        ),
      ),
    );
    return choice == null ? null : platform.applyEncoding(choice);
  }

  Future<void> open({Book? book, bool manual = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final String text;
    final Book opened;
    try {
      if (book == null) {
        final imported = manual
            ? await manualImport()
            : await widget.model.platform.pickBook();
        if (imported == null) return;
        opened = widget.model.acceptImport(imported);
        text = imported['text'] as String;
      } else {
        text = await widget.model.platform.readBook(book.id);
        widget.model.markOpened(book);
        opened = book;
      }
    } on PlatformException catch (e) {
      if (mounted)
        setState(
          () => error = e.message?.contains('50MiB') == true
              ? '50MiB 이하 TXT를 선택하세요.'
              : '파일을 열지 못했습니다. 서재 관리에서 인코딩을 선택해 보세요.',
        );
      return;
    } catch (_) {
      if (mounted)
        setState(() => error = '파일을 열지 못했습니다. 파일 상태와 접근 권한을 확인해 주세요.');
      return;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      ReaderRoute(
        builder: (_) =>
            ReaderScreen(model: widget.model, book: opened, text: text),
      ),
    );
    // Refresh the recent row with the reader's last recorded page.
    if (mounted) setState(() {});
  }

  Future<void> addFolder() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final folder = await widget.model.platform.pickFolder();
      if (folder != null) {
        final added = widget.model.addFolder(folder);
        if (mounted && !added)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('기존 즐겨찾기 폴더의 접근 권한을 갱신했습니다.')),
          );
      }
    } catch (_) {
      if (mounted) setState(() => error = '폴더를 추가하지 못했습니다. 폴더 읽기 권한을 허용해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> hideBook(Book book) async {
    var deleteOriginal = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('최근 이력에서 숨길까요?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(book.name),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: deleteOriginal,
                  onChanged: (value) =>
                      setDialogState(() => deleteOriginal = value ?? false),
                  title: const Text('기기 원본 파일도 삭제'),
                ),
                Text(
                  deleteOriginal
                      ? '기기의 원본 TXT 파일을 삭제하며 되돌릴 수 없습니다. 권한이 필요하면 시스템 선택기에서 같은 파일이나 폴더를 선택해 주세요. 앱 사본과 읽던 위치는 유지됩니다.'
                      : '원본 파일과 앱에 보관한 사본, 읽던 위치는 유지됩니다. 다시 열면 최근 이력에 표시됩니다.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('취소'),
            ),
            TextButton(
              style: deleteOriginal
                  ? TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    )
                  : null,
              onPressed: () => Navigator.pop(context, true),
              child: Text(deleteOriginal ? '원본 파일 삭제' : '이력에서 숨기기'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || confirmed != true) return;
    if (deleteOriginal) {
      setState(() {
        busy = true;
        error = null;
      });
      try {
        final deleted = await widget.model.platform.deleteRecentOriginal(
          book.id,
          book.sourceUri,
          book.name,
        );
        if (!mounted || !deleted) return;
      } on PlatformException catch (failure) {
        if (mounted) {
          setState(() => error = failure.message ?? '원본 파일을 삭제하지 못했습니다.');
        }
        return;
      } catch (_) {
        if (mounted) setState(() => error = '원본 파일을 삭제하지 못했습니다.');
        return;
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }
    setState(() => widget.model.hideBook(book));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleteOriginal
              ? '원본 파일을 삭제하고 이력을 숨겼습니다. 앱에 저장된 사본은 유지됩니다.'
              : '최근 이력에서 숨겼습니다.',
        ),
        action: deleteOriginal
            ? null
            : SnackBarAction(
                label: '실행 취소',
                onPressed: () {
                  if (!mounted || !book.hidden) return;
                  setState(() {
                    book.hidden = false;
                    widget.model.changed();
                  });
                },
              ),
      ),
    );
  }

  Future<void> removeFolder(FavoriteFolder folder) async {
    final confirmed = await confirmAction(
      context,
      title: '폴더 즐겨찾기를 해제할까요?',
      message: '${folder.name}\n\n원본 폴더와 파일, 앱의 읽기 사본은 유지됩니다.',
      confirmLabel: '즐겨찾기 해제',
    );
    if (!mounted || !confirmed) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.model.removeFolder(folder);
    } catch (_) {
      if (mounted) setState(() => error = '즐겨찾기를 해제하지 못했습니다. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = busy || widget.startupError != null;
    final query = search.text.trim().toLowerCase();
    final books = widget.model.books
        .where(
          (b) => filter == '숨김'
              ? b.hidden
              : !b.hidden &&
                    switch (filter) {
                      '읽는 중' =>
                        !b.finished && b.lastRead != null ||
                            !b.finished && b.offset > 0,
                      '완독' => b.finished,
                      '즐겨찾기' => b.favorite,
                      _ => true,
                    },
        )
        .where((book) => book.name.toLowerCase().contains(query))
        .toList();
    final folders =
        widget.model.folders
            .where((folder) => folder.name.toLowerCase().contains(query))
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return Scaffold(
      appBar: AppBar(
        title: const Text('고요'),
        actions: [
          IconButton(
            tooltip: '목록에서 읽기 설정',
            icon: const Icon(Icons.tune),
            onPressed: blocked
                ? null
                : () => showReadingSettings(context, widget.model),
          ),
          PopupMenuButton<String>(
            enabled: !blocked,
            tooltip: '서재 관리',
            onSelected: (v) {
              if (v == '인코딩 선택해서 열기') {
                open(manual: true);
              } else {
                records(v == '기록 내보내기');
              }
            },
            itemBuilder: (_) => [
              for (final label in ['인코딩 선택해서 열기', '기록 내보내기', '기록 가져오기'])
                PopupMenuItem(value: label, child: Text(label)),
            ],
          ),
          IconButton(
            tooltip: '앱과 글꼴 정보',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showLicensePage(
              context: context,
              applicationName: '고요 · TXT 리더',
              applicationVersion: '1.6.2',
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: busy
            ? null
            : (value) => setState(() {
                tab = value;
                search.clear();
                error = null;
              }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.auto_stories_outlined),
            selectedIcon: Icon(Icons.auto_stories),
            label: '최근 이력',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon: Icon(Icons.folder_special),
            label: '즐겨찾기 폴더',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: blocked
            ? null
            : tab == 0
            ? () => open()
            : addFolder,
        icon: Icon(tab == 0 ? Icons.add : Icons.create_new_folder_outlined),
        label: Text(tab == 0 ? 'TXT 불러오기' : '폴더 추가'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tab == 0 ? '최근 읽은 책' : '자주 읽는 폴더',
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                  ),
                  if (tab == 0)
                    DropdownButton<String>(
                      value: filter,
                      items: [
                        for (final f in ['전체', '읽는 중', '완독', '즐겨찾기', '숨김'])
                          DropdownMenuItem(value: f, child: Text(f)),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => filter = v);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(tab == 0 ? '연결 없이, 이야기 속으로.' : '폴더를 저장하고 TXT 파일을 바로 찾아보세요.'),
              const SizedBox(height: 16),
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Color.lerp(
                    Theme.of(context).colorScheme.surface,
                    Theme.of(context).colorScheme.onSurface,
                    .05,
                  ),
                  labelText: tab == 0 ? '최근 이력에서 책 제목 검색' : '즐겨찾기 폴더 검색',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '검색 지우기',
                          onPressed: () => setState(search.clear),
                          icon: const Icon(Icons.clear),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              if (busy) ...[
                const LinearProgressIndicator(),
                Text(tab == 0 ? '파일을 여는 중…' : '폴더를 여는 중…'),
              ],
              if (widget.startupError ?? error ?? widget.model.persistenceError
                  case final message?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Expanded(
                child: tab == 0
                    ? books.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.auto_stories_outlined,
                                    size: 56,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    query.isEmpty
                                        ? (widget.model.books.isEmpty
                                              ? '첫 번째 이야기를 추가해 보세요'
                                              : '최근 이력이 없습니다.')
                                        : '검색 결과가 없습니다.',
                                  ),
                                  if (query.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Text(
                                        'TXT 파일을 앱에 복사해 오프라인으로 보관합니다.',
                                      ),
                                    ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.only(bottom: 88),
                              itemCount: books.length,
                              separatorBuilder: (_, index) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final book = books[index];
                                return Card.filled(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerLow,
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                    contentPadding:
                                        const EdgeInsetsDirectional.only(
                                          start: 14,
                                          end: 4,
                                        ),
                                    iconColor: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    leading: PopupMenuButton<String>(
                                      tooltip: '도서 관리',
                                      enabled: !blocked,
                                      icon: Icon(
                                        book.favorite
                                            ? Icons.star
                                            : book.finished
                                            ? Icons.task_alt
                                            : Icons.more_vert,
                                        color: book.favorite
                                            ? (Theme.of(context).brightness ==
                                                      Brightness.dark
                                                  ? const Color(0xffe9c879)
                                                  : const Color(0xff916919))
                                            : null,
                                      ),
                                      onSelected: (v) => manage(book, v),
                                      itemBuilder: (_) => [
                                        PopupMenuItem(
                                          value: '즐겨찾기',
                                          child: Text(
                                            book.favorite
                                                ? '즐겨찾기 해제'
                                                : '즐겨찾기 추가',
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: '완독',
                                          child: Text(
                                            book.finished ? '완독 취소' : '완독 표시',
                                          ),
                                        ),
                                        const PopupMenuItem(
                                          value: '사본 삭제',
                                          child: Text('앱 사본 삭제'),
                                        ),
                                      ],
                                    ),
                                    title: Text(book.name),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          book.page != null
                                              ? (book.pages != null
                                                    ? '${book.page}쪽 / ${book.pages}쪽'
                                                    : '${book.page}쪽')
                                              : book.offset > 0
                                              ? '읽던 곳부터 계속 읽기'
                                              : '새로운 이야기',
                                        ),
                                        if (book.lastRead != null)
                                          Text(
                                            '마지막 읽기 ${book.lastRead}',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.labelSmall,
                                          ),
                                        if (book.page != null &&
                                            (book.pages ?? 0) > 0)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 6,
                                            ),
                                            child: LinearProgressIndicator(
                                              semanticsLabel: '읽기 진행률',
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              value: (book.page! / book.pages!)
                                                  .clamp(0.0, 1.0),
                                            ),
                                          ),
                                      ],
                                    ),
                                    trailing: book.hidden
                                        ? IconButton(
                                            tooltip: '숨김 복원',
                                            icon: const Icon(Icons.restore),
                                            onPressed: blocked
                                                ? null
                                                : () => manage(book, '복원'),
                                          )
                                        : IconButton(
                                            tooltip: '이력에서 지우기',
                                            icon: const Icon(Icons.close),
                                            onPressed: blocked
                                                ? null
                                                : () => hideBook(book),
                                          ),
                                    onTap: blocked
                                        ? null
                                        : () => open(book: book),
                                  ),
                                );
                              },
                            )
                    : folders.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.folder_special_outlined, size: 56),
                            const SizedBox(height: 16),
                            Text(
                              query.isEmpty
                                  ? '자주 읽는 폴더를 추가해 보세요'
                                  : '검색 결과가 없습니다.',
                            ),
                            if (query.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text('선택한 폴더와 하위 폴더의 TXT 파일을 탐색합니다.'),
                              ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 88),
                        itemCount: folders.length,
                        itemBuilder: (context, index) {
                          final folder = folders[index];
                          return Card.filled(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerLow,
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              contentPadding: const EdgeInsetsDirectional.only(
                                start: 14,
                                end: 4,
                              ),
                              iconColor: Theme.of(context).colorScheme.primary,
                              leading: const Icon(
                                Icons.folder_special_outlined,
                              ),
                              title: Text(folder.name),
                              subtitle: const Text('폴더 열기 · TXT 파일 검색'),
                              trailing: IconButton(
                                tooltip: '즐겨찾기 해제',
                                color:
                                    Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xffe9c879)
                                    : const Color(0xff916919),
                                icon: const Icon(Icons.star),
                                onPressed: blocked
                                    ? null
                                    : () => removeFolder(folder),
                              ),
                              onTap: blocked
                                  ? null
                                  : () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => FolderScreen(
                                          model: widget.model,
                                          folder: folder,
                                        ),
                                      ),
                                    ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
