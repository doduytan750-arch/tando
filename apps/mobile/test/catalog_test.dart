import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tando/core/auth_api.dart';
import 'package:tando/core/catalog_panel.dart';
import 'package:tando/core/catalog_images.dart';

class CatalogFixture implements AuthApi {
  static const group = {'id': 'g', 'name': 'Siro', 'active': true, 'sortOrder': 0};
  static const product = {'id': 'p', 'groupId': 'g', 'groupName': 'Siro',
    'name': 'Siro trái cây', 'sku': 'SIRO', 'unit': 'Chai', 'active': true,
    'priceVnd': 95000, 'minPriceVnd': 95000, 'maxPriceVnd': 110000,
    'hasVariants': true, 'imageKey': null};
  @override
  Future<AuthReply> call(String path, {String method = 'GET', Map<String, Object?>? body, String? token}) async {
    expect(token, 'fixture.signed');
    if (path == '/api/v1/catalog/groups') return const AuthReply({'groups': [group]});
    if (path == '/api/v1/catalog/products/search') {
      expect(method, 'POST');
      expect(body?['offset'], 0);
      return const AuthReply({'products': [product], 'nextOffset': null});
    }
    if (path == '/api/v1/catalog/products/p') {
      return const AuthReply({'product': {...product, 'description': 'Mô tả mẫu',
        'optionName1': 'Hương vị', 'optionName2': null,
        'variants': [
          {'id': 'a', 'sku': 'SIRO-A', 'value1': 'Dâu', 'value2': '', 'priceVnd': 95000},
          {'id': 'b', 'sku': 'SIRO-B', 'value1': 'Đào', 'value2': '', 'priceVnd': 110000},
        ]}});
    }
    throw const AuthFailure('not_found', 404);
  }
}

void main() {
  test('price formatting and image reference whitelist', () {
    expect(money(95000), '95.000đ');
    expect(CatalogImages.valid('550e8400-e29b-41d4-a716-446655440000.jpg'), isTrue);
    expect(CatalogImages.valid('https://example.invalid/a.jpg'), isFalse);
    expect(CatalogImages.valid('../admin/signing'), isFalse);
  });

  testWidgets('customer product detail popup shows description and each variant price', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CatalogPanel(
      admin: false, api: CatalogFixture(), token: 'fixture.signed', sessionError: (_) => fail('unexpected auth failure'),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Siro trái cây'), findsOneWidget);
    expect(find.textContaining('95.000đ – 110.000đ'), findsOneWidget);
    await tester.tap(find.text('Siro trái cây'));
    await tester.pumpAndSettle();
    expect(find.text('Mô tả mẫu'), findsOneWidget);
    expect(find.text('Dâu'), findsOneWidget);
    expect(find.text('Đào'), findsOneWidget);
    expect(find.text('95.000đ'), findsOneWidget);
    expect(find.text('110.000đ'), findsOneWidget);
    expect(find.text('Đóng'), findsOneWidget);
  });
}
