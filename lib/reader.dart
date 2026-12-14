import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'model.dart';
import 'reading_tools.dart';
import 'scroll_reader.dart';
import 'pagination.dart';
import 'platform.dart';
import 'page_jump_dialog.dart';
import 'page_count_summary.dart';
import 'page_index_controller.dart';
import 'reading_settings_sheet.dart';

class ReaderRoute extends MaterialPageRoute<void> {
  ReaderRoute({required super.builder}) : super(allowSnapshotting: false);

  // Reveal the live list without replaying the outgoing reader frame.
  @override
  Duration get reverseTransitionDuration => Duration.zero;
}

class ReaderScreen extends StatefulWidget {
  final LibraryModel model;
  final Book book;
  final String text;
  const ReaderScreen({
    super.key,
    required this.model,
    required this.book,
    required this.text,
  });
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver {
  PageSession? session;
  PageIndexController? pageIndex;
  int generation = 0;
  int scrollEpoch = 0;
  int? previousOffset;
  void syncDisplay() => unawaited(
    widget.model.platform.display(settings.brightness, settings.awake),
  );
  Future<void> tools() async {
    if (paginating || menuOpen) return;
    menuOpen = true;
    int? result;
    try {
      result = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ReadingTools(
          text: widget.text,
          book: widget.book,
          previous: previousOffset,
          save: () {
            widget.model.save();
            setState(() {});
          },
        ),
      );
    } finally {
      menuOpen = false;
    }
    if (!mounted || result == null) return;
    previousOffset = widget.book.offset;
    widget.book.offset = result.clamp(0, widget.text.length);
    session?.seekOffset(widget.book.offset);
    recordPage();
    setState(() => scrollEpoch++);
    unawaited(widget.model.save());
  }

  void scrolled(int offset) {
    if (!mounted || session == null || menuOpen || !settings.scroll) return;
    session!.seekOffset(offset);
    widget.book.offset = offset;
    recordPage();
    setState(() {});
    unawaited(widget.model.save());
  }

  bool paginating = true, menuOpen = false, pageJumpOpen = false;
  String? layoutKey;
  double dragDistance = 0;
  static final Map<String, Future<void>> loadedFonts = {};
  static final Set<String> readyFonts = {};
  ReadingSettings get settings => widget.model.settings;
  @override
  void initState() {
    super.initState();
    syncDisplay();
    WidgetsBinding.instance.addObserver(this);
    widget.model.platform.setReading(settings.volumeTurns);
    ReaderPlatform.channel.setMethodCallHandler((call) async {
      if (call.method == 'volume' && !menuOpen)
        turn(call.arguments == 'next' ? 1 : -1);
    });
    // Font metrics must be loaded before pagination, including the initial font.
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      pageIndex?.flush();
      widget.model.save();
    }
  }

  @override
  void dispose() {
    generation++;
    pageIndex?.close();
    pageIndex = null;
    session?.dispose();
    widget.model.save();
    WidgetsBinding.instance.removeObserver(this);
    ReaderPlatform.channel.setMethodCallHandler(null);
    widget.model.platform.setReading(false);
    unawaited(widget.model.platform.display(-1, false));
    super.dispose();
  }

  void recordPage() {
    final active = session;
    if (active == null) return;
    widget.book.page = active.currentPage;
    widget.book.pages = active.totalPages;
  }

  Future<void> paginate(Size size, int token) async {
    final position = widget.book.offset;
    final style = settings.style;
    final spacing = settings.paragraphSpace;
    final font = settings.font;
    if (font != memomentFamily && !readyFonts.contains(font)) {
      try {
        await loadedFonts.putIfAbsent(font, () {
          final loader = FontLoader(font)
            ..addFont(
              rootBundle.load(switch (font) {
                'Jua' => 'assets/fonts/Jua-Regular.ttf',
                'Pretendard' => 'assets/fonts/pretendard.ttf',
                'MaruBuri' => 'assets/fonts/MaruBuri-Regular.otf',
                'GowunDodum' => 'assets/fonts/GowunDodum-Regular.ttf',
                _ => 'assets/fonts/ridi.otf',
              }),
            );
          return loader.load();
        });
        readyFonts.add(font);
      } finally {
        loadedFonts.remove(font);
      }
    }
    if (!mounted || token != generation) return;
    final next = PageSession(
      text: widget.text,
      offset: position,
      size: size,
      style: style,
      spacing: spacing,
    );
    pageIndex?.close();
    pageIndex = null;
    session?.dispose();
    setState(() {
      session = next;
      paginating = false;
    });
    // The page number becomes known as the index is restored or counted.
    next.addListener(recordPage);
    recordPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && token == generation && identical(session, next))
        preparePageIndex(next, token);
    });
  }

  Future<void> preparePageIndex(PageSession active, int token) async {
    bool valid() =>
        mounted && token == generation && identical(session, active);
    final layout =
        'goyo-lines-v3/fonts-20261028/flutter-3.35.7/${active.size.width}/${active.size.height}/'
        '${active.style.fontFamily}/${active.style.fontSize}/${active.style.height}/${active.spacing}/${active.style.letterSpacing}';
    if (!valid()) return;
    final controller = PageIndexController(
      session: active,
      load: () => widget.model.platform.loadPageIndex(widget.book.id, layout),
      save: (token, ends) => widget.model.platform.savePageIndex(
        widget.book.id,
        layout,
        token,
        ends,
      ),
    );
    pageIndex = controller;
    await controller.start();
  }

  void turn(int direction) {
    if (menuOpen ||
        paginating ||
        session == null ||
        !session!.move(direction)) {
      return;
    }
    setState(() => scrollEpoch++);
    widget.book.offset = session!.range.start;
    recordPage();
    unawaited(widget.model.save());
  }

  Future<void> showPageJump() async {
    final active = session;
    if (paginating || active == null || menuOpen) return;
    menuOpen = true;
    pageJumpOpen = true;
    PageJumpSelection? selection;
    try {
      selection = await showDialog<PageJumpSelection>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PageJumpDialog(
          session: active,
          isCurrent: () => mounted && !paginating && identical(active, session),
        ),
      );
    } finally {
      menuOpen = false;
      pageJumpOpen = false;
      // Reconcile any deferred viewport change, even when the user cancels.
      if (mounted) setState(() {});
    }
    if (!mounted || selection == null) return;
    previousOffset = widget.book.offset;
    scrollEpoch++;
    active.seekOffset(selection.offset);
    setState(() {});
    widget.book.offset = active.range.start;
    recordPage();
    unawaited(widget.model.save());
    if (selection.actualPage != null &&
        selection.actualPage != selection.requestedPage) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('마지막 페이지(${selection.actualPage}쪽)로 이동했습니다.')),
      );
    }
  }

  Future<void> showSettings() async {
    menuOpen = true;
    var volumeTurns = settings.volumeTurns;
    try {
      final returnToList = await showReadingSettings(
        context,
        widget.model,
        canReturnToList: true,
        onChanged: () {
          if (!mounted) return;
          syncDisplay();
          if (volumeTurns != settings.volumeTurns) {
            volumeTurns = settings.volumeTurns;
            widget.model.platform.setReading(volumeTurns);
          }
          setState(() {});
        },
      );
      if (mounted && returnToList == true) Navigator.of(context).pop();
    } finally {
      menuOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = settings.colors(
      settings.theme,
      MediaQuery.platformBrightnessOf(context),
    );
    return Theme(
      data: Theme.of(context).copyWith(
        iconTheme: IconThemeData(color: colors.ink),
        colorScheme: Theme.of(context).colorScheme.copyWith(
          onSurface: colors.ink,
          onSurfaceVariant:
              contrastRatio((
                    page: colors.page,
                    ink: Color.lerp(colors.page, colors.ink, .75)!,
                  )) >=
                  4.5
              ? Color.lerp(colors.page, colors.ink, .75)
              : colors.ink,
          surface: colors.page,
        ),
      ),
      child: Scaffold(
        backgroundColor: colors.page,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          maintainBottomViewPadding: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(
                (constraints.maxWidth - 48)
                    .clamp(1, double.infinity)
                    .toDouble(),
                (constraints.maxHeight - 84)
                    .clamp(1, double.infinity)
                    .toDouble(),
              );
              final key =
                  '${size.width}/${size.height}/${settings.font}/${settings.fontSize}/${settings.lineHeight}/${settings.paragraphSpace}';
              // IME/status/navigation bar changes must not dispose the session
              // being used by a modal jump. Apply its source offset first, then
              // reflow to the latest viewport after the dialog has closed.
              if (key != layoutKey && !pageJumpOpen) {
                layoutKey = key;
                pageIndex?.close();
                pageIndex = null;
                session?.dispose();
                session = null;
                paginating = true;
                final token = ++generation;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && token == generation) paginate(size, token);
                });
              }
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (event) {
                  if (settings.taps != '상하') {
                    final x = event.localPosition.dx / constraints.maxWidth;
                    if (x > settings.zone && x < 1 - settings.zone) {
                      showSettings();
                      return;
                    }
                    turn((x > .5) == (settings.taps == '오른손') ? 1 : -1);
                    return;
                  }
                  final midpoint = constraints.maxHeight / 2;
                  turn(event.localPosition.dy < midpoint ? -1 : 1);
                },
                onHorizontalDragStart: (_) => dragDistance = 0,
                onHorizontalDragUpdate: (event) =>
                    dragDistance += event.delta.dx,
                onHorizontalDragEnd: (event) {
                  final speed = event.primaryVelocity ?? 0;
                  if (dragDistance.abs() > 40 || speed.abs() > 100) {
                    final motion = dragDistance.abs() > 40
                        ? dragDistance
                        : speed;
                    turn(motion < 0 ? 1 : -1);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                  child: Column(
                    children: [
                      Expanded(
                        child: paginating
                            ? const Center(child: CircularProgressIndicator())
                            : settings.scroll
                            ? ScrollReader(
                                key: ValueKey((session, scrollEpoch)),
                                session: session!,
                                ink: colors.ink,
                                onPosition: scrolled,
                              )
                            : Align(
                                alignment: Alignment.topLeft,
                                child: Semantics(
                                  label: widget.text.substring(
                                    session!.range.start,
                                    session!.range.end,
                                  ),
                                  textDirection: TextDirection.ltr,
                                  child: CustomPaint(
                                    size: session!.size,
                                    painter: LinePagePainter(
                                      session!.lineLayout,
                                      session!.range.layout!,
                                      colors.ink,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 40,
                        child: ListenableBuilder(
                          listenable: Listenable.merge([session]),
                          builder: (context, _) => Row(
                            children: [
                              IconButton(
                                tooltip: '이전 페이지',
                                onPressed:
                                    !paginating && session?.canPrevious == true
                                    ? () => turn(-1)
                                    : null,
                                icon: const Icon(Icons.chevron_left),
                                visualDensity: VisualDensity.compact,
                              ),
                              Expanded(
                                child: paginating
                                    ? const Text(
                                        '페이지 구성 중…',
                                        textAlign: TextAlign.center,
                                      )
                                    : PageCountSummary(
                                        session: session!,
                                        compact: true,
                                      ),
                              ),
                              IconButton(
                                tooltip: '책갈피 및 본문 검색',
                                onPressed: paginating ? null : tools,
                                icon: Icon(
                                  widget.book.marks.containsKey(
                                        widget.book.offset,
                                      )
                                      ? Icons.bookmark
                                      : Icons.bookmark_outline,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              IconButton(
                                tooltip: '페이지 이동',
                                onPressed: paginating ? null : showPageJump,
                                icon: const Icon(Icons.find_in_page_outlined),
                                visualDensity: VisualDensity.compact,
                              ),
                              IconButton(
                                tooltip: '읽기 설정',
                                onPressed: showSettings,
                                icon: const Icon(Icons.tune),
                                visualDensity: VisualDensity.compact,
                              ),
                              IconButton(
                                tooltip: '다음 페이지',
                                onPressed:
                                    !paginating && session?.canNext == true
                                    ? () => turn(1)
                                    : null,
                                icon: const Icon(Icons.chevron_right),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
