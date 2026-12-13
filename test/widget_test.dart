import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/main.dart';

void main() {
  testWidgets('窄屏呈现底部导航栏且默认零内置源引导', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const GemiNekoApp());

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('零内置源 · 纯本地客户端'), findsOneWidget);
  });

  testWidgets('宽屏呈现桌面侧栏并支持粘贴导入外部片源', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const GemiNekoApp());

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('导入外部片源'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      '{"api_site":{"demo":{"name":"测试站","api":"https://demo.example.test/api.php/provide/vod"}}}',
    );
    await tester.tap(find.text('解析并载入'));
    await tester.pumpAndSettle();

    expect(find.text('测试站'), findsOneWidget);
  });
}
