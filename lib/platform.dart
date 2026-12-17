import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/services.dart';
import 'folder_models.dart';

/// Android SAF and app-private persistence. No network or broad storage access.
class ReaderPlatform {
  static const channel = MethodChannel('txt_viewer/storage');
  Future<Map<String, dynamic>?> pickBook() async {
    final result = await channel.invokeMapMethod<String, dynamic>('pickBook');
    return result == null ? null : _withText(result);
  }

  Future<Map<String, dynamic>> _withText(Map<String, dynamic> result) async => {
    ...result,
    'text': await File(result['path'] as String).readAsString(),
  };

  Future<Map<String, dynamic>> applyEncoding(String encoding) async =>
      _withText(
        (await channel.invokeMapMethod<String, dynamic>('preview', {
          'encoding': encoding,
          'apply': true,
        }))!,
      );
  Future<String?> selectPreview() =>
      channel.invokeMethod<String>('selectPreview');
  Future<String?> preview(String encoding) =>
      channel.invokeMethod<String>('preview', {'encoding': encoding});
  Future<String?> records(String? raw) =>
      channel.invokeMethod<String>('records', raw);
  Future<void> removeCopy(String id) => channel.invokeMethod('removeCopy', id);
  Future<void> display(double brightness, bool awake) async {
    try {
      await channel.invokeMethod('display', {
        'brightness': brightness,
        'awake': awake,
      });
    } on MissingPluginException {
      return;
    }
  }

  Future<FavoriteFolder?> pickFolder() async {
    final result = await channel.invokeMapMethod<String, dynamic>('pickFolder');
    return result == null ? null : FavoriteFolder.fromJson(result);
  }

  Future<FolderListing> listFolder(
    String treeUri, {
    String? parentUri,
    String query = '',
  }) async {
    return listExpanded(treeUri, parentUri, query, 1);
  }

  Future<FolderListing> listExpanded(
    String treeUri,
    String? parentUri,
    String query,
    int factor,
  ) async {
    final result = await channel.invokeMapMethod<String, dynamic>(
      'listFolder',
      {
        'treeUri': treeUri,
        'parentUri': parentUri,
        'query': query,
        'factor': factor,
      },
    );
    return FolderListing.fromJson(result!);
  }

  Future<bool> authorizeFolder(String uri) async =>
      await channel.invokeMapMethod<String, dynamic>('authorizeFolder', uri) !=
      null;
  Future<void> deleteDocument(
    String treeUri,
    String documentUri,
    String expectedName,
  ) => channel.invokeMethod('deleteDocument', {
    'treeUri': treeUri,
    'documentUri': documentUri,
    'expectedName': expectedName,
  });

  Future<bool> deleteRecentOriginal(
    String id,
    String? sourceUri,
    String name,
  ) async {
    final args = {'id': id, 'sourceUri': sourceUri, 'name': name};
    final permission = await channel.invokeMethod<String>(
      'deleteRecentOriginal',
      args,
    );
    if (permission == null) return true;
    if (permission.isNotEmpty) {
      if (!await authorizeFolder(permission)) return false;
      await deleteDocument(permission, sourceUri!, name);
      return true;
    }
    return await channel.invokeMethod<bool>('selectOriginalToDelete', args) ??
        false;
  }

  Future<void> cancelFolderScan() => channel.invokeMethod('cancelFolderScan');
  Future<void> releaseFolder(String uri) =>
      channel.invokeMethod('releaseFolder', uri);
  Future<Map<String, dynamic>> importDocument(String uri) async => _withText(
    (await channel.invokeMapMethod<String, dynamic>('importDocument', uri))!,
  );

  Future<Map<String, dynamic>?> loadPageIndex(String bookId, String layout) =>
      channel.invokeMapMethod<String, dynamic>('loadPageIndex', {
        'bookId': bookId,
        'layout': layout,
      });
  Future<void> savePageIndex(
    String bookId,
    String layout,
    String token,
    List<int> ends,
  ) => channel.invokeMethod('savePageIndex', {
    'bookId': bookId,
    'layout': layout,
    'token': token,
    'ends': Int32List.fromList(ends),
  });

  Future<String> readBook(String id) async => File(
    (await channel.invokeMethod<String>('readBook', id))!,
  ).readAsString();
  Future<String?> loadState() => channel.invokeMethod<String>('loadState');
  bool _recovering = false;
  Future<String?> backupState() async {
    _recovering = true;
    return channel.invokeMethod<String>('backupState');
  }

  Future<void> saveState(String state) async {
    await channel.invokeMethod('saveState', {
      'raw': state,
      'recovering': _recovering,
    });
    _recovering = false;
  }

  Future<void> setReading(bool enabled) =>
      channel.invokeMethod('setReading', enabled);
}
