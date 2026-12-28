import 'dart:async';

import 'package:flutter_quill/flutter_quill.dart' show QuillRawEditorState;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';

/// What a text menu may offer: copy, cut, paste, select all, and typing by
/// camera (into a field). Never Share, Look Up, Search Web or the phone's
/// text actions such as Translate, each of which hands the words to
/// another app (hipaa-program REQUEST-scarab item 15; Grey 2026-12-27).
/// Flutter adds Share on Android and iOS, Look Up and Search Web on iOS
/// (EditableTextState.shareEnabled, lookUpEnabled, searchWebEnabled), and
/// the phone's text actions as custom items; [ScarabClipboard] also lists
/// no text actions and never passes a Share on to the phone.
const Set<ContextMenuButtonType> keptMenuButtons = {
  ContextMenuButtonType.copy,
  ContextMenuButtonType.cut,
  ContextMenuButtonType.paste,
  ContextMenuButtonType.selectAll,
  ContextMenuButtonType.liveTextInput,
  ContextMenuButtonType.delete,
};

/// [items] without anything that hands words to another app.
List<ContextMenuButtonItem> keptItems(List<ContextMenuButtonItem> items) => [
  for (final item in items)
    if (keptMenuButtons.contains(item.type)) item,
];

/// The menu for every text field and selectable text in Scarab
/// (`contextMenuBuilder`): Flutter's own, less what [keptItems] drops.
Widget scarabTextMenu(BuildContext context, EditableTextState state) =>
    AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: keptItems(state.contextMenuButtonItems),
    );

/// The menu for the note editor and reader: flutter_quill's own
/// (QuillRawEditorConfig.defaultContextMenuBuilder), less what [keptItems]
/// drops.
Widget scarabNoteMenu(BuildContext context, QuillRawEditorState state) =>
    TextFieldTapRegion(
      child: AdaptiveTextSelectionToolbar.buttonItems(
        anchors: state.contextMenuAnchors,
        buttonItems: keptItems(state.contextMenuButtonItems),
      ),
    );

/// The menu for the recovery code alone: Copy puts the selected code on
/// the phone's clipboard, marked sensitive, so it can go to a password
/// manager ([ScarabClipboard.copySensitive]). A copy by keyboard shortcut
/// still goes to Scarab's own clipboard.
Widget recoveryCodeMenu(BuildContext context, EditableTextState state) {
  final value = state.textEditingValue;
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: state.contextMenuAnchors,
    buttonItems: [
      for (final item in keptItems(state.contextMenuButtonItems))
        if (item.type == ContextMenuButtonType.copy)
          ContextMenuButtonItem(
            type: ContextMenuButtonType.copy,
            onPressed: () {
              final words = value.selection.textInside(value.text);
              state.hideToolbar();
              unawaited(ScarabClipboard.instance.copySensitive(words));
            },
          )
        else
          item,
    ],
  );
}
