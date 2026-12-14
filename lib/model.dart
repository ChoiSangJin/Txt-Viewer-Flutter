import 'dart:convert';
import 'package:flutter/material.dart';
import 'platform.dart';
import 'folder_models.dart';

enum ReaderTheme {
  system('시스템'),
  light('아이보리', 0xfff8f4ea, 0xff333333),
  sepia('세피아', 0xfff1e7d0, 0xff3e2f23),
  dark('차콜', 0xff1e1e1e, 0xffd8d3c8),
  green('다크 그린', 0xff1b2a22, 0xffcfdccb),
  black('AMOLED 블랙', 0xff000000, 0xffd0d0d0),
  sage('세이지', 0xffe3ebdd, 0xff303a2f),
  midnight('미드나잇', 0xff17212d, 0xffc4cdd8),
  paper('페이퍼', 0xfff2f2f0, 0xff292929),
  custom('사용자 지정');

  final String label;
  final int? background, foreground;
  const ReaderTheme(this.label, [this.background, this.foreground]);
}

typedef ReadingColors = ({Color page, Color ink});

double contrastRatio(ReadingColors colors) {
  final a = colors.page.computeLuminance() + .05;
  final b = colors.ink.computeLuminance() + .05;
  return a > b ? a / b : b / a;
}

const memomentFamily = 'MemomentKkukkukk';
const fontNames = {
  'RIDIBatang': '리디바탕',
  'MaruBuri': '마루 부리',
  'GowunDodum': '고운 돋움',
  'Jua': '배민 주아체',
  'Pretendard': '프리텐다드',
  memomentFamily: '메모먼트 꾹꾹체',
};

class ReadingSettings {
  String font = 'RIDIBatang';
  double fontSize = 20, lineHeight = 1.7, paragraphSpace = 12;
  ReaderTheme theme = ReaderTheme.system;
  ReadingColors custom = (
    page: const Color(0xfff8f4ea),
    ink: const Color(0xff333333),
  );
  ReadingColors colors(ReaderTheme choice, Brightness brightness) {
    if (choice == ReaderTheme.custom) return custom;
    if (choice == ReaderTheme.system)
      choice = brightness == Brightness.dark
          ? ReaderTheme.dark
          : ReaderTheme.light;
    return (page: Color(choice.background!), ink: Color(choice.foreground!));
  }

  String taps = '상하';
  double zone = .3, brightness = -1;
  bool awake = false, scroll = false;
  bool volumeTurns = true;
  Map<String, dynamic> toJson() => {
    'font': font,
    'size': fontSize,
    'height': lineHeight,
    'paragraph': paragraphSpace,
    'theme': theme.name,
    'customPage': custom.page.toARGB32(),
    'customInk': custom.ink.toARGB32(),
    'volumeTurns': volumeTurns,
    'taps': taps,
    'zone': zone,
    'brightness': brightness,
    'awake': awake,
    'scroll': scroll,
  };
  ReadingSettings();
  ReadingSettings.fromJson(Map<String, dynamic> json) {
    final page = json['customPage'], ink = json['customInk'];
    if (page is int && ink is int) {
      final pair = (
        page: Color(page | 0xff000000),
        ink: Color(ink | 0xff000000),
      );
      if (contrastRatio(pair) >= 4.5) custom = pair;
    }
    if (['상하', '오른손', '왼손'].contains(json['taps'])) taps = json['taps'];
    zone = ((json['zone'] as num?) ?? .3).clamp(.2, .45).toDouble();
    brightness = ((json['brightness'] as num?) ?? -1).clamp(-1, 1).toDouble();
    awake = json['awake'] == true;
    scroll = json['scroll'] == true;
    volumeTurns = json['volumeTurns'] != false;
    if (fontNames.containsKey(json['font'])) {
      font = json['font'] as String;
    }
    fontSize = ((json['size'] as num?)?.toDouble() ?? 20)
        .clamp(14, 36)
        .toDouble();
    lineHeight = ((json['height'] as num?)?.toDouble() ?? 1.7)
        .clamp(1.2, 2.4)
        .toDouble();
    paragraphSpace = ((json['paragraph'] as num?)?.toDouble() ?? 12)
        .clamp(0, 32)
        .toDouble();
    theme = ReaderTheme.values.firstWhere(
      (v) => v.name == json['theme'],
      orElse: () => ReaderTheme.system,
    );
  }
  TextStyle get style => TextStyle(
    fontFamily: font,
    fontSize: fontSize,
    height: lineHeight,
    letterSpacing: 0.2,
  );
}

class Book {
  final String id;
  String name;
  final String? sourceUri;
  int offset;
  // Page shown when the book was last read; null until the reader has counted it.
  int? page, pages;
  bool favorite = false, finished = false;
  String? lastRead;
  final marks = <int, String>{};
  bool hidden;
  Book(
    this.id,
    this.name, {
    this.offset = 0,
    this.sourceUri,
    this.hidden = false,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'offset': offset,
    'page': page,
    'pages': pages,
    'sourceUri': sourceUri,
    'hidden': hidden,
    'favorite': favorite,
    'finished': finished,
    'lastRead': lastRead,
    'marks': marks.map((k, v) => MapEntry(k.toString(), v)),
  };
  Book.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      sourceUri = json['sourceUri'] as String?,
      hidden = json['hidden'] as bool? ?? false,
      page = json['page'] as int?,
      pages = json['pages'] as int?,
      offset = (json['offset'] as int? ?? 0).clamp(0, 1 << 31) {
    favorite = json['favorite'] == true;
    finished = json['finished'] == true;
    lastRead = json['lastRead'] as String?;
    for (final e in (json['marks'] as Map? ?? {}).entries) {
      final k = int.tryParse(e.key.toString());
      if (k != null && k >= 0 && e.value is String) marks[k] = e.value;
    }
  }
}

class LibraryModel extends ChangeNotifier {
  final ReaderPlatform platform;
  ReadingSettings settings = ReadingSettings();
  ReadingSettings? savedSettings;
  final List<Book> books = [];
  final List<FavoriteFolder> folders = [];
  final Map<String, FolderLocation> folderLocations = {};
  final _folderListings = <(String, String?), FolderListing>{};

  FolderListing? cachedFolderListing(String tree, String? parent) {
    final key = (tree, parent);
    final listing = _folderListings.remove(key);
    if (listing != null) _folderListings[key] = listing;
    return listing;
  }

  void cacheFolderListing(String tree, String? parent, FolderListing listing) {
    final key = (tree, parent);
    _folderListings.remove(key);
    _folderListings[key] = listing;
    if (_folderListings.length > 20) {
      _folderListings.remove(_folderListings.keys.first);
    }
  }

  void invalidateFolderListings(String tree) {
    _folderListings.removeWhere((key, _) => key.$1 == tree);
  }

  Future<void> _writes = Future.value();
  String? persistenceError;
  LibraryModel(this.platform);
  bool localFontReady = false;
  Future<void> restoreLocalFont() async {
    try {
      localFontReady = await platform.loadLocalFont(pick: false);
    } catch (_) {
      localFontReady = false;
    }
  }

  void _checkFont() {
    if (localFontReady) return;
    for (final value in [settings, savedSettings]) {
      if (value?.font == memomentFamily) value!.font = 'RIDIBatang';
    }
  }

  Future<void> load() async {
    try {
      final raw = await platform.loadState();
      if (raw == null) return;
      _restore(raw);
    } catch (_) {
      final previous = await platform.backupState();
      if (previous == null) rethrow;
      _restore(previous);
      await save();
    }
  }

  void _restore(String raw) {
    final copy = LibraryModel(platform);
    copy._decode(jsonDecode(raw) as Map<String, dynamic>);
    settings = copy.settings;
    savedSettings = copy.savedSettings;
    _checkFont();
    books
      ..clear()
      ..addAll(copy.books);
    folders
      ..clear()
      ..addAll(copy.folders);
    folderLocations
      ..clear()
      ..addAll(copy.folderLocations);
  }

  void _decode(Map<String, dynamic> json) {
    settings = ReadingSettings.fromJson(
      json['settings'] as Map<String, dynamic>,
    );
    if (json['savedSettings'] case final Map<String, dynamic> saved) {
      savedSettings = ReadingSettings.fromJson(saved);
    }
    if (json['folderLocations'] case final Map<String, dynamic> locations) {
      for (final entry in locations.entries) {
        folderLocations[entry.key] = FolderLocation.fromJson(
          entry.value as Map<String, dynamic>,
        );
      }
    }
    folders.addAll(
      ((json['folders'] as List?) ?? []).map(
        (value) =>
            FavoriteFolder.fromJson(Map<String, dynamic>.from(value as Map)),
      ),
    );
    books.addAll(
      (json['books'] as List).map(
        (v) => Book.fromJson(v as Map<String, dynamic>),
      ),
    );
  }

  Future<void> save() {
    final raw = jsonEncode({
      'settings': settings.toJson(),
      'savedSettings': savedSettings?.toJson(),
      'folderLocations': folderLocations.map(
        (uri, location) => MapEntry(uri, location.toJson()),
      ),
      'folders': folders.map((folder) => folder.toJson()).toList(),
      'books': books.map((b) => b.toJson()).toList(),
    });
    _writes = _writes.then((_) async {
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          await platform.saveState(raw);
          if (persistenceError != null) {
            persistenceError = null;
            notifyListeners();
          }
          return;
        } catch (error) {
          if (attempt == 2) {
            persistenceError = '읽기 기록을 저장하지 못했습니다: $error';
            notifyListeners();
          } else {
            await Future<void>.delayed(
              Duration(milliseconds: 150 * (attempt + 1)),
            );
          }
        }
      }
    });
    return _writes;
  }

  String exportRecords() => jsonEncode({
    'format': 'goyo-1',
    'settings': settings.toJson(),
    'savedSettings': savedSettings?.toJson(),
    'books': [for (final b in books) b.toJson()..remove('sourceUri')],
  });
  int importRecords(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    if (data['format'] != 'goyo-1') throw const FormatException();
    final incoming = LibraryModel(platform).._decode(data);
    final byId = {for (final b in incoming.books) b.id: b};
    var count = 0;
    for (final book in books) {
      final b = byId[book.id];
      if (b == null) continue;
      book
        ..offset = b.offset
        ..page = null
        ..pages = null
        ..favorite = b.favorite
        ..finished = b.finished
        ..hidden = b.hidden
        ..lastRead = b.lastRead;
      book.marks
        ..clear()
        ..addAll(b.marks);
      count++;
    }
    settings = incoming.settings;
    savedSettings = incoming.savedSettings;
    _checkFont();
    changed();
    return count;
  }

  Book acceptImport(Map<String, dynamic> imported) {
    final id = imported['id'] as String;
    final source = imported['sourceUri'] as String?;
    final matches = books.where(
      (book) => book.id == id || (source != null && book.sourceUri == source),
    );
    final book = matches.isEmpty
        ? Book(id, imported['name'] as String, sourceUri: source)
        : matches.first;
    book.name = imported['name'] as String;
    markOpened(book);
    return book;
  }

  Iterable<Book> get recentBooks => books.where((book) => !book.hidden);

  void markOpened(Book book) {
    book.lastRead = DateTime.now().toIso8601String().split('T').first;
    book.hidden = false;
    books.remove(book);
    books.insert(0, book);
    changed();
  }

  void hideBook(Book book) {
    book.hidden = true;
    changed();
  }

  bool addFolder(FavoriteFolder folder) {
    if (folders.any((value) => value.uri == folder.uri)) return false;
    folders.add(folder);
    changed();
    return true;
  }

  void setFolderSort(String uri, bool newestFirst) {
    final index = folders.indexWhere((folder) => folder.uri == uri);
    if (index < 0 || folders[index].newestFirst == newestFirst) return;
    final folder = folders[index];
    folders[index] = FavoriteFolder(
      uri: folder.uri,
      name: folder.name,
      newestFirst: newestFirst,
    );
    changed();
  }

  Future<void> removeFolder(FavoriteFolder folder) async {
    await platform.releaseFolder(folder.uri);
    folders.removeWhere((value) => value.uri == folder.uri);
    folderLocations.remove(folder.uri);
    invalidateFolderListings(folder.uri);
    changed();
  }

  void changed() {
    notifyListeners();
    save();
  }
}
