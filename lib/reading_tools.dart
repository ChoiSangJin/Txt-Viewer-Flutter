import 'package:flutter/material.dart';
import 'model.dart';

Future<int?> findText(
  String text,
  String query,
  int from,
  bool forward,
  bool Function() cancelled,
) async {
  if (query.isEmpty) return null;
  const step = 65536;
  var pos = from.clamp(0, text.length);
  while (!cancelled()) {
    final start = forward ? pos : (pos - step).clamp(0, pos);
    final end = forward ? (pos + step).clamp(pos, text.length) : pos;
    final chunk = text.substring(
      start,
      (end + query.length - 1).clamp(end, text.length),
    );
    final hit = forward ? chunk.indexOf(query) : chunk.lastIndexOf(query);
    if (hit >= 0) return start + hit;
    if (forward ? end == text.length : start == 0) return null;
    pos = forward ? end : start;
    await Future<void>.delayed(Duration.zero);
  }
  return null;
}

class ReadingTools extends StatefulWidget {
  final String text;
  final Book book;
  final VoidCallback save;
  final int? previous;
  const ReadingTools({
    super.key,
    required this.text,
    required this.book,
    required this.save,
    this.previous,
  });
  @override
  State<ReadingTools> createState() => _ReadingToolsState();
}

class _ReadingToolsState extends State<ReadingTools> {
  String query = '';
  int? hit;
  int token = 0;
  String status = '';
  late final note = TextEditingController(
    text: widget.book.marks[widget.book.offset],
  );
  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> search(bool forward) async {
    if (query.isEmpty) return;
    final version = ++token;
    final start = hit == null
        ? (forward ? 0 : widget.text.length)
        : hit! + (forward ? 1 : 0);
    setState(() => status = '검색 중…');
    bool cancelled() => !mounted || version != token;
    final result = await findText(
      widget.text,
      query,
      start,
      forward,
      cancelled,
    );
    if (cancelled()) return;
    setState(() {
      if (result != null) hit = result;
      status = result == null ? '더 이상 결과가 없습니다.' : '';
    });
  }

  String excerpt(int offset) => widget.text
      .substring(offset, (offset + 90).clamp(offset, widget.text.length))
      .replaceAll('\n', ' ');
  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final marks = book.marks.keys.toList()..sort();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(18),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('책갈피 · 본문 검색', style: TextStyle(fontSize: 20)),
                ),
                IconButton(
                  tooltip: '닫기',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (widget.previous != null)
              TextButton.icon(
                onPressed: () => Navigator.pop(context, widget.previous),
                icon: const Icon(Icons.undo),
                label: const Text('이전 위치로 돌아가기'),
              ),
            TextField(
              maxLength: 200,
              decoration: const InputDecoration(labelText: '본문 검색'),
              onChanged: (v) {
                setState(() {
                  token++;
                  query = v;
                  hit = null;
                  status = '';
                });
              },
              onSubmitted: (_) => search(true),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => search(false),
                  child: const Text('이전 결과'),
                ),
                FilledButton.tonal(
                  onPressed: () => search(true),
                  child: const Text('다음 결과'),
                ),
              ],
            ),
            if (status.isNotEmpty) Text(status),
            if (hit != null)
              ListTile(
                title: Text(excerpt(hit!)),
                trailing: const Icon(Icons.arrow_forward),
                onTap: () => Navigator.pop(context, hit),
              ),
            const Divider(),
            TextField(
              controller: note,
              maxLength: 160,
              decoration: const InputDecoration(labelText: '현재 위치 메모 (선택)'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text(
                book.marks.containsKey(book.offset) ? '메모 수정' : '현재 위치 책갈피 추가',
              ),
              onPressed: () {
                setState(() => book.marks[book.offset] = note.text.trim());
                widget.save();
              },
            ),
            for (final offset in marks)
              ListTile(
                title: Text(
                  book.marks[offset]!.isEmpty
                      ? '책갈피 · ${(100 * offset / widget.text.length).toStringAsFixed(1)}%'
                      : book.marks[offset]!,
                ),
                subtitle: Text(
                  excerpt(offset.clamp(0, widget.text.length)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(context, offset),
                trailing: IconButton(
                  tooltip: '책갈피 삭제',
                  icon: const Icon(Icons.bookmark_remove_outlined),
                  onPressed: () {
                    setState(() => book.marks.remove(offset));
                    widget.save();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
