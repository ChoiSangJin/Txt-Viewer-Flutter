import 'dart:async';
import 'package:flutter/material.dart';
import 'folder_models.dart';
import 'model.dart';
import 'reader.dart';
import 'reading_settings_sheet.dart';
import 'confirmation.dart';

class FolderScreen extends StatefulWidget {
  final LibraryModel model;
  final FavoriteFolder folder;
  const FolderScreen({super.key, required this.model, required this.folder});
  @override
  State<FolderScreen> createState() => _FolderScreenState();
}

class _FolderScreenState extends State<FolderScreen> {
  final search = TextEditingController();
  final List<FolderEntry> trail = [];
  late ScrollController scroll;
  FolderListing listing = const FolderListing([]);
  Timer? debounce;
  int generation = 0;
  bool loading = true, opening = false;
  bool hasListing = false;
  late bool newestFirst;
  String? error;
  @override
  void initState() {
    super.initState();
    newestFirst = widget.folder.newestFirst;
    final location = widget.model.folderLocations[widget.folder.uri];
    if (location != null) trail.addAll(location.trail);
    scroll = ScrollController(initialScrollOffset: location?.scroll ?? 0);
    refresh();
  }

  @override
  void dispose() {
    generation++;
    debounce?.cancel();
    search.dispose();
    scroll.dispose();
    widget.model.platform.cancelFolderScan();
    super.dispose();
  }

  int factor = 1;
  Future<void> refresh({bool expand = false}) async {
    factor = expand ? factor + 1 : 1;
    debounce?.cancel();
    final token = ++generation;
    final tree = widget.folder.uri;
    final parent = trail.isEmpty ? null : trail.last.uri;
    final query = search.text.trim();
    final cached = expand
        ? listing
        : query.isEmpty
        ? widget.model.cachedFolderListing(tree, parent)
        : null;
    setState(() {
      loading = true;
      hasListing = cached != null;
      listing = cached ?? const FolderListing([]);
      error = null;
    });
    try {
      final result = expand
          ? await widget.model.platform.listExpanded(
              tree,
              parent,
              query,
              factor,
            )
          : await widget.model.platform.listFolder(
              tree,
              parentUri: parent,
              query: query,
            );
      if (!mounted || token != generation) return;
      if (!expand && query.isEmpty)
        widget.model.cacheFolderListing(tree, parent, result);
      setState(() {
        listing = result;
        hasListing = true;
      });
    } catch (_) {
      if (mounted && token == generation) {
        widget.model.invalidateFolderListings(tree);
        setState(() {
          hasListing = false;
          error =
              '폴더를 읽지 못했습니다. 저장 장치 연결과 접근 권한을 확인해 주세요. '
              '권한이 해제됐다면 즐겨찾기에서 삭제 후 폴더를 다시 추가해 주세요.';
        });
      }
    } finally {
      if (mounted && token == generation) setState(() => loading = false);
    }
  }

  void searchChanged(String value) {
    debounce?.cancel();
    generation++;
    widget.model.platform.cancelFolderScan();
    if (value.trim().isEmpty) {
      refresh();
      return;
    }
    setState(() {
      loading = true;
      hasListing = false;
      error = null;
    });
    debounce = Timer(const Duration(milliseconds: 300), refresh);
  }

  void enter(FolderEntry entry) {
    debounce?.cancel();
    search.clear();
    trail.add(entry);
    resetLocation();
    refresh();
  }

  void up() {
    debounce?.cancel();
    search.clear();
    trail.removeLast();
    resetLocation();
    refresh();
  }

  void rememberLocation(double offset) {
    if (search.text.trim().isNotEmpty) return;
    widget.model.folderLocations[widget.folder.uri] = FolderLocation(
      trail,
      offset,
    );
    unawaited(widget.model.save());
  }

  void resetLocation() {
    if (scroll.hasClients) scroll.jumpTo(0);
    rememberLocation(0);
  }

  Future<void> open(FolderEntry entry) async {
    if (opening) return;
    setState(() {
      opening = true;
      error = null;
    });
    final Book book;
    final String text;
    try {
      final imported = await widget.model.platform.importDocument(entry.uri);
      book = widget.model.acceptImport(imported);
      text = imported['text'] as String;
    } catch (_) {
      if (mounted)
        setState(() => error = '파일을 열지 못했습니다. 파일이 이동되었거나 접근할 수 없는 상태일 수 있습니다.');
      return;
    } finally {
      if (mounted) setState(() => opening = false);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      ReaderRoute(
        builder: (_) =>
            ReaderScreen(model: widget.model, book: book, text: text),
      ),
    );
  }

  Future<void> authorizeDeletion() async {
    if (opening) return;
    setState(() => opening = true);
    try {
      if (await widget.model.platform.authorizeFolder(widget.folder.uri))
        await refresh();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('같은 폴더를 선택하고 쓰기 권한을 허용해 주세요. 저장소가 삭제를 지원해야 합니다.'),
          ),
        );
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> deleteFile(FolderEntry entry) async {
    if (opening || entry.isDirectory || !entry.canDelete) return;
    final confirmed = await confirmAction(
      context,
      title: '원본 파일을 삭제할까요?',
      message:
          '${[widget.folder.name, ...trail.map((e) => e.name), entry.path].join('/')}\n\n기기의 원본 파일이 삭제되며 앱에서 되돌릴 수 없습니다. 최근 이력의 앱 사본과 읽던 위치는 유지됩니다.',
      confirmLabel: '원본 파일 삭제',
      destructive: true,
    );
    if (!mounted || !confirmed) return;
    setState(() => opening = true);
    var succeeded = false;
    try {
      await widget.model.platform.deleteDocument(
        widget.folder.uri,
        entry.uri,
        entry.name,
      );
      succeeded = true;
    } catch (_) {
      // Refresh even after a provider error: its response may have been lost.
    }
    if (!mounted) return;
    widget.model.invalidateFolderListings(widget.folder.uri);
    await refresh();
    if (!mounted) return;
    setState(() => opening = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          succeeded
              ? '원본 파일을 삭제했습니다.'
              : '삭제 완료를 확인하지 못했습니다. 파일 상태와 삭제 권한을 확인해 주세요.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = [...listing.entries];
    if (newestFirst)
      entries.sort((a, b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
        final compared = b.modified.compareTo(a.modified);
        return compared == 0 ? a.path.compareTo(b.path) : compared;
      });
    return PopScope(
      canPop: trail.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && trail.isNotEmpty && !opening) up();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(trail.isEmpty ? widget.folder.name : trail.last.name),
          leading: BackButton(
            onPressed: opening
                ? null
                : () {
                    if (trail.isNotEmpty) {
                      up();
                    } else {
                      Navigator.pop(context);
                    }
                  },
          ),
          actions: [
            IconButton(
              tooltip: '목록에서 읽기 설정',
              icon: const Icon(Icons.tune),
              onPressed: opening
                  ? null
                  : () => showReadingSettings(context, widget.model),
            ),
            IconButton(
              tooltip: '폴더 새로고침',
              onPressed: opening ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
            PopupMenuButton<bool>(
              tooltip: '정렬',
              initialValue: newestFirst,
              onSelected: (value) {
                setState(() => newestFirst = value);
                widget.model.setFolderSort(widget.folder.uri, value);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: false, child: Text('이름순')),
                PopupMenuItem(value: true, child: Text('최근 수정순')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      [
                        widget.folder.name,
                        ...trail.map((e) => e.name),
                      ].join(' / '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: search,
                      onChanged: searchChanged,
                      enabled: !opening,
                      decoration: InputDecoration(
                        labelText: '이 폴더와 하위 폴더에서 TXT 검색',
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        suffixIcon: search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: '폴더 검색 지우기',
                                onPressed: () {
                                  search.clear();
                                  searchChanged('');
                                },
                                icon: const Icon(Icons.clear),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              if ((loading && !hasListing) || opening)
                const LinearProgressIndicator(),
              if (error case final message?)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (hasListing &&
                  error == null &&
                  entries.any(
                    (entry) =>
                        !entry.isDirectory &&
                        entry.supportsDelete &&
                        !entry.canDelete,
                  ))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      const Expanded(child: Text('읽기 전용 파일이 있습니다.')),
                      TextButton(
                        onPressed: opening ? null : authorizeDeletion,
                        child: const Text('삭제 권한 허용'),
                      ),
                    ],
                  ),
                ),
              if (hasListing && error == null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('${entries.length}개 항목'),
                  ),
                ),
              if (hasListing && error == null && listing.truncated)
                factor < 5
                    ? TextButton(
                        onPressed: loading ? null : () => refresh(expand: true),
                        child: const Text('일부 결과 표시 중 · 더 불러오기'),
                      )
                    : const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          '파일이 많아 일부 결과만 표시합니다. 하위 폴더를 열거나 검색어를 구체화해 주세요.',
                        ),
                      ),
              Expanded(
                child: loading && !hasListing
                    ? const SizedBox.expand()
                    : error != null
                    ? Center(
                        child: FilledButton.tonal(
                          onPressed: refresh,
                          child: const Text('다시 시도'),
                        ),
                      )
                    : entries.isEmpty
                    ? Center(
                        child: Text(
                          search.text.trim().isEmpty
                              ? '이 폴더에 TXT 파일이나 하위 폴더가 없습니다.'
                              : '검색 결과가 없습니다.',
                        ),
                      )
                    : NotificationListener<ScrollEndNotification>(
                        onNotification: (event) {
                          rememberLocation(event.metrics.pixels);
                          return false;
                        },
                        child: ListView.builder(
                          controller: scroll,
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            return ListTile(
                              leading: Icon(
                                entry.isDirectory
                                    ? Icons.folder_outlined
                                    : Icons.description_outlined,
                              ),
                              title: Text(entry.name),
                              subtitle: search.text.trim().isEmpty
                                  ? null
                                  : Text(entry.path),
                              trailing: entry.isDirectory
                                  ? const Icon(Icons.chevron_right)
                                  : IconButton(
                                      tooltip: entry.canDelete
                                          ? '원본 파일 삭제'
                                          : entry.supportsDelete
                                          ? '삭제하려면 폴더 쓰기 권한을 허용해 주세요'
                                          : '이 저장소는 파일 삭제를 지원하지 않습니다',
                                      onPressed:
                                          loading || opening || !entry.canDelete
                                          ? null
                                          : () => deleteFile(entry),
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.error,
                                      icon: const Icon(Icons.delete_outline),
                                    ),
                              onTap: opening
                                  ? null
                                  : () => entry.isDirectory
                                        ? enter(entry)
                                        : open(entry),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
