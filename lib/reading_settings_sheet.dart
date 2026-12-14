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
                  ExpansionTile(
                    title: const Text('터치 영역 · 스크롤 · 화면'),
                    children: [
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final mode in ['상하', '오른손', '왼손'])
                            ChoiceChip(
                              label: Text(mode),
                              selected: settings.taps == mode,
                              onSelected: (_) =>
                                  change(() => settings.taps = mode),
                            ),
                        ],
                      ),
                      if (settings.taps != '상하') ...[
                        Text(
                          '양쪽 영역 각 ${(settings.zone * 100).round()}% · 중앙 설정',
                        ),
                        Slider(
                          value: settings.zone,
                          min: .2,
                          max: .45,
                          divisions: 5,
                          onChanged: (v) => change(() => settings.zone = v),
                        ),
                      ],
                      SwitchListTile(
                        title: const Text('세로 스크롤'),
                        value: settings.scroll,
                        onChanged: (v) => change(() => settings.scroll = v),
                      ),
                      SwitchListTile(
                        title: const Text('화면 꺼짐 방지'),
                        value: settings.awake,
                        onChanged: (v) => change(() => settings.awake = v),
                      ),
                      SwitchListTile(
                        title: const Text('독서 화면 밝기 조절'),
                        value: settings.brightness >= 0,
                        onChanged: (v) =>
                            change(() => settings.brightness = v ? 0.5 : -1),
                      ),
                      if (settings.brightness >= 0)
                        Slider(
                          value: settings.brightness.clamp(.05, 1),
                          min: .05,
                          onChanged: (v) =>
                              change(() => settings.brightness = v),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    title: const Text('볼륨 버튼으로 페이지 이동'),
                    value: settings.volumeTurns,
                    onChanged: (value) =>
                        change(() => settings.volumeTurns = value),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: UniqueKey(),
                    initialValue: settings.font,
                    decoration: const InputDecoration(labelText: '글꼴'),
                    isExpanded: true,
                    items: [
                      for (final entry in fontNames.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(
                            entry.value,
                            style: TextStyle(
                              fontFamily:
                                  entry.key == memomentFamily &&
                                      !model.localFontReady
                                  ? null
                                  : entry.key,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (v) async {
                      if (v == null) return;
                      if (v == memomentFamily && !model.localFontReady) {
                        refresh(() {});
                        final pick = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('메모먼트 꾹꾹체'),
                            content: const Text(
                              '기기에 저장한 메모먼트 꾹꾹체 원본 TTF 또는 OTF 파일을 선택하세요. 앱에 한 번 저장하면 오프라인에서도 사용할 수 있습니다.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('취소'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('글꼴 선택'),
                              ),
                            ],
                          ),
                        );
                        if (!context.mounted || pick != true) return;
                        try {
                          model.localFontReady = await model.platform
                              .loadLocalFont(pick: true);
                          if (!model.localFontReady || !context.mounted) return;
                        } catch (_) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('메모먼트 꾹꾹체 원본 글꼴 파일을 확인해 주세요.'),
                              ),
                            );
                          return;
                        }
                      }
                      change(() => settings.font = v);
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
                        _ThemeChip(
                          theme: theme,
                          settings: settings,
                          onTap: () => change(() => settings.theme = theme),
                        ),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      icon: const Icon(Icons.palette_outlined),
                      label: const Text('사용자 색상 편집'),
                      onPressed: () async {
                        final result = await showDialog<ReadingColors>(
                          context: context,
                          builder: (_) => _ColorEditor(settings.custom),
                        );
                        if (result != null && context.mounted)
                          change(() {
                            settings.custom = result;
                            settings.theme = ReaderTheme.custom;
                          });
                      },
                    ),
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

class _ThemeChip extends StatelessWidget {
  final ReaderTheme theme;
  final ReadingSettings settings;
  final VoidCallback onTap;
  const _ThemeChip({
    required this.theme,
    required this.settings,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final colors = settings.colors(
      theme,
      MediaQuery.platformBrightnessOf(context),
    );
    final selected = settings.theme == theme;
    final scheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => onTap(),
      label: Text(theme.label),
      labelStyle: TextStyle(color: colors.ink),
      color: WidgetStatePropertyAll(colors.page),
      checkmarkColor: colors.ink,
      side: BorderSide(
        color: selected ? scheme.primary : scheme.outline,
        width: selected ? 2 : 1,
      ),
    );
  }
}

class _ColorEditor extends StatefulWidget {
  final ReadingColors initial;
  const _ColorEditor(this.initial);
  @override
  State<_ColorEditor> createState() => _ColorEditorState();
}

class _ColorEditorState extends State<_ColorEditor> {
  late Color? page = widget.initial.page, ink = widget.initial.ink;
  Widget field(String label, Color initial, ValueChanged<Color?> update) {
    return TextFormField(
      initialValue: initial
          .toARGB32()
          .toRadixString(16)
          .substring(2)
          .toUpperCase(),
      decoration: InputDecoration(labelText: label, hintText: '예: F8F4EA'),
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (value) {
        final hex = value.trim().replaceFirst(RegExp(r'^#'), '');
        setState(
          () => update(
            RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)
                ? Color(0xff000000 | int.parse(hex, radix: 16))
                : null,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final pair = page == null || ink == null ? null : (page: page!, ink: ink!);
    final ratio = pair == null ? 0.0 : contrastRatio(pair);
    return AlertDialog(
      scrollable: true,
      title: const Text('사용자 색상 편집'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field('배경색', widget.initial.page, (c) => page = c),
          field('글자색', widget.initial.ink, (c) => ink = c),
          const SizedBox(height: 16),
          if (pair != null)
            Container(
              color: pair.page,
              padding: const EdgeInsets.all(16),
              child: Text('고요한 밤, 책을 펼쳤다.', style: TextStyle(color: pair.ink)),
            ),
          const SizedBox(height: 8),
          Text(
            pair == null
                ? '색상은 6자리 HEX로 입력하세요.'
                : '명암비 ${ratio.toStringAsFixed(2)}:1 · 4.5:1 이상 필요',
            style: TextStyle(
              color: ratio < 4.5 ? Theme.of(context).colorScheme.error : null,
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
          onPressed: ratio < 4.5 ? null : () => Navigator.pop(context, pair),
          child: const Text('적용'),
        ),
      ],
    );
  }
}
