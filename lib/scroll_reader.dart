import 'package:flutter/material.dart';
import 'pagination.dart';

/// Grow in either direction from the saved text offset, without laying out the whole book.
class ScrollReader extends StatefulWidget {
  final PageSession session;
  final Color ink;
  final ValueChanged<int> onPosition;
  const ScrollReader({
    super.key,
    required this.session,
    required this.ink,
    required this.onPosition,
  });
  @override
  State<ScrollReader> createState() => _ScrollReaderState();
}

class _ScrollReaderState extends State<ScrollReader> {
  final center = UniqueKey();
  final controller = ScrollController();
  late final starts = <int, int>{
    0: widget.session.range.start,
    1: widget.session.range.end,
  };
  int current = 0, first = 0, last = 1;
  @override
  void initState() {
    super.initState();
    controller.addListener(update);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void update() {
    final i = (controller.offset / widget.session.size.height).floor();
    if (i == current ||
        starts[i] == null ||
        starts[i]! >= widget.session.text.length)
      return;
    current = i;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && current == i) widget.onPosition(starts[i]!);
    });
  }

  Widget? buildPage(int index) {
    final s = widget.session;
    final layout = s.lineLayout;
    while (index < first) {
      final end = starts[first]!;
      if (end == 0) return null;
      starts[--first] = layout.previous(end).start;
    }
    while (index > last) {
      final begin = starts[last]!;
      if (begin >= s.text.length) return null;
      starts[++last] = layout.page(begin, 0).end;
    }
    final start = starts[index]!;
    if (start >= s.text.length) return null;
    final page = index < 0
        ? layout.previous(starts[index + 1]!)
        : layout.page(start, 0);
    starts[index + 1] = page.end;
    return Semantics(
      label: s.text.substring(start, page.end),
      child: CustomPaint(painter: LinePagePainter(layout, page, widget.ink)),
    );
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    controller: controller,
    center: center,
    slivers: [
      SliverFixedExtentList.builder(
        itemExtent: widget.session.size.height,
        itemBuilder: (_, i) => buildPage(-i - 1),
      ),
      SliverFixedExtentList.builder(
        key: center,
        itemExtent: widget.session.size.height,
        itemBuilder: (_, i) => buildPage(i),
      ),
    ],
  );
}
