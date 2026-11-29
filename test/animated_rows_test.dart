import 'package:flutter_test/flutter_test.dart';
import 'package:kanade/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

Widget _rows(List<String> items) => Directionality(
  textDirection: TextDirection.ltr,
  child: AnimatedRows<String>(
    items: items,
    keyOf: (s) => s,
    itemBuilder: (_, s) => SizedBox(height: 40, child: Text(s)),
  ),
);

/// 行实际占的高度（收起时里面的内容不变，外面的 SizeTransition 变矮）。
double _height(WidgetTester tester, String row) => tester
    .getSize(
      find.ancestor(of: find.text(row), matching: find.byType(SizeTransition)),
    )
    .height;

List<String> _shown(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text))) t.data!,
];

void main() {
  testWidgets('新增的行展开进来，删掉的行收起后拿掉', (tester) async {
    await tester.pumpWidget(_rows(['a', 'b', 'c']));
    expect(_shown(tester), ['a', 'b', 'c']);

    await tester.pumpWidget(_rows(['a', 'n', 'c']));
    // 删掉的 b 留在原位淡出，新的 n 按新顺序插进来
    expect(_shown(tester), ['a', 'b', 'n', 'c']);
    await tester.pump(const Duration(milliseconds: 140));
    final b = _height(tester, 'b');
    expect(b, greaterThan(0));
    expect(b, lessThan(40));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['a', 'n', 'c']);
    expect(_height(tester, 'n'), 40);
  });

  testWidgets('移出途中又加回来就展开回去', (tester) async {
    await tester.pumpWidget(_rows(['a', 'b']));
    await tester.pumpWidget(_rows(['a']));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(_rows(['a', 'b']));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['a', 'b']);
    expect(_height(tester, 'b'), 40);
  });

  testWidgets('换顺序不丢行也不重复', (tester) async {
    await tester.pumpWidget(_rows(['a', 'b', 'c']));
    await tester.pumpWidget(_rows(['c', 'a', 'b']));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['c', 'a', 'b']);
  });

  testWidgets('key 重复只留第一行', (tester) async {
    await tester.pumpWidget(_rows(['a', 'b', 'a']));
    expect(_shown(tester), ['a', 'b']);
    await tester.pumpWidget(_rows(['b', 'a', 'b']));
    await tester.pumpAndSettle();
    expect(_shown(tester), ['b', 'a']);
  });

  testWidgets('sliver 只构建看得见的行，增删换顺序照常', (tester) async {
    Widget sliver(List<String> items) => Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: 200,
        child: CustomScrollView(
          slivers: [
            AnimatedRows<String>.sliver(
              items: items,
              keyOf: (s) => s,
              itemBuilder: (_, s) => SizedBox(height: 40, child: Text(s)),
            ),
          ],
        ),
      ),
    );
    final many = [for (var i = 0; i < 100; i++) '$i'];
    await tester.pumpWidget(sliver(many));
    expect(find.text('0'), findsOneWidget);
    expect(find.text('99'), findsNothing);

    await tester.pumpWidget(sliver(['2', 'new', ...many.skip(3)]));
    await tester.pumpAndSettle();
    expect(_shown(tester).take(3), ['2', 'new', '3']);
  });
}
