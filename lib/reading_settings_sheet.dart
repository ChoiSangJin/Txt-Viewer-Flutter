import 'package:flutter/material.dart';
import 'model.dart';
import 'numeric_reading_setting.dart';

Future<bool?> showReadingSettings(
  BuildContext context,
  LibraryModel model, {
  VoidCallback? onChanged,
  bool canReturnToList = false,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  builder: (context) => StatefulBuilder(
    builder: (context, refresh) {
      final settings = model.settings;
      void change(VoidCallback action) {
        action();
        model.changed();
        refresh(() {});
        onChanged?.call();
      }

      return SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text('읽기 설정', style: TextStyle(fontSize: 22)),
                      ),
                      IconButton(
                        tooltip: '설정 닫기',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    title: const Text('좌우 탭으로 페이지 이동'),
                    value: settings.tapTurns,
                    onChanged: (value) =>
                        change(() => settings.tapTurns = value),
                  ),
                  SwitchListTile(
                    title: const Text('볼륨 버튼으로 페이지 이동'),
                    value: settings.volumeTurns,
                    onChanged: (value) =>
                        change(() => settings.volumeTurns = value),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: ValueKey(settings.font),
                    initialValue: settings.font,
                    decoration: const InputDecoration(labelText: '글꼴'),
                    items: const [
                      DropdownMenuItem(
                        value: 'RIDIBatang',
                        child: Text('리디바탕'),
                      ),
                      DropdownMenuItem(value: 'MaruBuri', child: Text('마루 부리')),
                      DropdownMenuItem(
                        value: 'GowunDodum',
                        child: Text('고운 돋움'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) change(() => settings.font = v);
                    },
                  ),
                  const SizedBox(height: 16),
                  NumericReadingSetting(
                    label: '글자 크기',
                    value: settings.fontSize,
                    min: 14,
                    max: 36,
                    onChanged: (v) => change(() => settings.fontSize = v),
                  ),
                  NumericReadingSetting(
                    label: '줄 간격',
                    value: settings.lineHeight,
                    min: 1.2,
                    max: 2.4,
                    onChanged: (v) => change(() => settings.lineHeight = v),
                  ),
                  NumericReadingSetting(
                    label: '문단 여백',
                    value: settings.paragraphSpace,
                    min: 0,
                    max: 32,
                    onChanged: (v) => change(() => settings.paragraphSpace = v),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final theme in ReaderTheme.values)
                        ChoiceChip(
                          label: Text(switch (theme) {
                            ReaderTheme.system => '시스템',
                            ReaderTheme.light => '아이보리',
                            ReaderTheme.sepia => '세피아',
                            ReaderTheme.dark => '차콜',
                            ReaderTheme.green => '다크 그린',
                            ReaderTheme.black => 'AMOLED 블랙',
                          }),
                          selected: settings.theme == theme,
                          onSelected: (_) =>
                              change(() => settings.theme = theme),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => change(() {
                          model.settings = ReadingSettings();
                        }),
                        child: const Text('기본값 복원'),
                      ),
                      TextButton(
                        onPressed: () => change(() {
                          model.savedSettings = ReadingSettings.fromJson(
                            settings.toJson(),
                          );
                        }),
                        child: const Text('현재 설정 저장'),
                      ),
                      TextButton(
                        onPressed: model.savedSettings == null
                            ? null
                            : () => change(() {
                                model.settings = ReadingSettings.fromJson(
                                  model.savedSettings!.toJson(),
                                );
                              }),
                        child: const Text('저장한 설정 적용'),
                      ),
                    ],
                  ),
                  if (canReturnToList)
                    TextButton.icon(
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.library_books_outlined),
                      label: const Text('서재로 돌아가기'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  ),
);
