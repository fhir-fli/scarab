import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

const _words = 'Achieng blood pressure';

final _android = TargetPlatformVariant.only(TargetPlatform.android);

/// The phone offers a text action, as Translate does.
void _phoneOffersTranslate() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMessageHandler(
        SystemChannels.processText.name,
        (m) async {
          final call = const StandardMethodCodec().decodeMethodCall(m);
          return const StandardMethodCodec().encodeSuccessEnvelope(
            call.method == 'ProcessText.queryTextActions'
                ? {'translate': 'Translate'}
                : null,
          );
        },
      );
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(SystemChannels.processText.name, null),
  );
}

Future<void> _field(
  WidgetTester tester, {
  EditableTextContextMenuBuilder? menu,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: TextField(
            controller: TextEditingController(text: _words),
            contextMenuBuilder:
                menu ??
                (context, state) => AdaptiveTextSelectionToolbar.editableText(
                  editableTextState: state,
                ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _selectable(
  WidgetTester tester, {
  EditableTextContextMenuBuilder? menu,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SelectableText(
            _words,
            contextMenuBuilder:
                menu ??
                (context, state) => AdaptiveTextSelectionToolbar.editableText(
                  editableTextState: state,
                ),
          ),
        ),
      ),
    ),
  );
}

/// Long-presses the first word, which selects it and opens the menu.
Future<void> _openMenu(WidgetTester tester, Finder target) async {
  await tester.longPressAt(tester.getTopLeft(target) + const Offset(12, 10));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    "a text field's menu: Flutter's own offers Share and Translate; "
    "Scarab's offers neither",
    (tester) async {
      _phoneOffersTranslate();
      await _field(tester);
      await _openMenu(tester, find.byType(TextField));
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Translate'), findsOneWidget);

      await _field(tester, menu: scarabTextMenu);
      await tester.pumpAndSettle();
      await _openMenu(tester, find.byType(TextField));
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Cut'), findsOneWidget);
      expect(find.text('Share'), findsNothing);
      expect(find.text('Translate'), findsNothing);
    },
    variant: _android,
  );

  testWidgets(
    "selectable text's menu: Flutter's own offers Share; Scarab's does "
    'not',
    (tester) async {
      _phoneOffersTranslate();
      await _selectable(tester);
      await _openMenu(tester, find.byType(SelectableText));
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Translate'), findsOneWidget);

      await _selectable(tester, menu: scarabTextMenu);
      await tester.pumpAndSettle();
      await _openMenu(tester, find.byType(SelectableText));
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Share'), findsNothing);
      expect(find.text('Translate'), findsNothing);
    },
    variant: _android,
  );

  testWidgets(
    "the recovery code's Copy goes to the phone's clipboard, marked "
    "sensitive, and not to Scarab's own",
    (tester) async {
      final sent = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ScarabClipboard.channel, (call) async {
            sent.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(ScarabClipboard.channel, null),
      );
      ScarabClipboard.instance.clear();
      await _selectable(tester, menu: recoveryCodeMenu);
      await _openMenu(tester, find.byType(SelectableText));
      expect(find.text('Share'), findsNothing);
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(sent.single.method, 'copySensitive');
      expect(sent.single.arguments, 'Achieng');
      expect(ScarabClipboard.instance.text, isNull);
    },
    variant: _android,
  );

  test('only copy, cut, paste, select all, delete and camera typing are '
      'kept', () {
    final kept = keptItems([
      for (final type in ContextMenuButtonType.values)
        ContextMenuButtonItem(type: type, onPressed: () {}),
    ]).map((i) => i.type);
    expect(kept.toSet(), {
      ContextMenuButtonType.copy,
      ContextMenuButtonType.cut,
      ContextMenuButtonType.paste,
      ContextMenuButtonType.selectAll,
      ContextMenuButtonType.delete,
      ContextMenuButtonType.liveTextInput,
    });
  });
}
