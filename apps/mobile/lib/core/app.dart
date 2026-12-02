import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'contact_panel.dart';
import 'ui_feedback.dart';
import 'account_panel.dart';
import 'admin_order_panel.dart';
import 'crm_panel.dart';
import 'notification_panel.dart';
import 'auth_api.dart';
import 'auth_gate.dart';
import 'brand_logo.dart';
import 'catalog_panel.dart';
import 'ordering_panel.dart';
import 'update_gate.dart';
import 'retained_tabs.dart';

enum AppChannel { admin, customer }

class TandoApp extends StatefulWidget {
  const TandoApp({super.key, required this.channel, this.authApi, this.sessionStore,
    this.updatesEnabled, this.appBuilder});
  final AppChannel channel;
  final AuthApi? authApi;
  final SessionStore? sessionStore;
  final bool? updatesEnabled;
  final TransitionBuilder? appBuilder;

  @override
  State<TandoApp> createState() => _TandoAppState();
}

class _TandoAppState extends State<TandoApp> {
  late final AuthApi _api = widget.authApi ?? TandoAuthApi();
  late final SessionStore _store = widget.sessionStore ?? AndroidSessionStore();

  @override
  void dispose() {
    final api = _api;
    if (widget.authApi == null && api is TandoAuthApi) api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final admin = widget.channel == AppChannel.admin;
    return MaterialApp(
      title: admin ? 'Tân Đô Sales' : 'Tân Đô Order',
      debugShowCheckedModeBanner: false,
      builder: widget.appBuilder,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: admin ? const Color(0xFF17549C) : const Color(0xFF18764C),
        ),
        useMaterial3: true,
      ),
      home: UpdateGate(
        enabled: widget.updatesEnabled,
        builder: (context, check, panel) => AuthGate(
          admin: admin, api: _api,
          store: _store,
          checkUpdate: check, updatePanel: panel,
          builder: (account, token, api, logout, sessionError) => _FoundationShell(
            channel: widget.channel, account: account, token: token, api: api,
            logout: logout, sessionError: sessionError, checkUpdate: check, updatePanel: panel,
          ),
        ),
      ),
    );
  }
}

class _FoundationShell extends StatefulWidget {
  const _FoundationShell({
    required this.channel, required this.account, required this.token,
    required this.api, required this.logout, required this.sessionError,
    this.checkUpdate, this.updatePanel,
  });
  final AppChannel channel;
  final AuthAccount account;
  final String token;
  final AuthApi api;
  final VoidCallback logout;
  final ValueChanged<AuthFailure> sessionError;
  final VoidCallback? checkUpdate;
  final Widget? updatePanel;

  @override
  State<_FoundationShell> createState() => _FoundationShellState();
}

class _FoundationShellState extends State<_FoundationShell> {
  int selected = 0;
  bool cartOpen = false;
  String? targetOrderId;
  int orderSerial = 0;
  OrderingClient get ordering => OrderingClient(widget.api, widget.token);
  void openCart() => setState(() => cartOpen = true);
  void openAccount() => setState(() { cartOpen = false; selected = 4; });
  void openOrders() => setState(() { cartOpen = false; selected = widget.channel == AppChannel.admin ? 1 : 3; targetOrderId = null; });
  void openNotifiedOrder(String id) => setState(() {
    cartOpen = false; selected = widget.channel == AppChannel.admin ? 1 : 3;
    targetOrderId = id; orderSerial++;
  });

  @override
  Widget build(BuildContext context) {
    final admin = widget.channel == AppChannel.admin;
    final tabs = admin
        ? const [
            ('Tổng quan', Icons.dashboard_outlined),
            ('Đơn hàng', Icons.receipt_long_outlined),
            ('Khách hàng', Icons.people_outline),
            ('Sản phẩm', Icons.inventory_2_outlined),
            ('Cài đặt', Icons.settings_outlined),
          ]
        : const [
            ('Trang chủ', Icons.home_outlined),
            ('Sản phẩm', Icons.storefront_outlined),
            ('Đặt nhanh', Icons.flash_on_outlined),
            ('Đơn hàng', Icons.receipt_long_outlined),
            ('Tài khoản', Icons.person_outline),
          ];
    const accountIndex = 4;
    final productsIndex = admin ? 3 : 1;
    return Scaffold(
      appBar: AppBar(
        leading: cartOpen ? IconButton(tooltip: 'Quay lại', icon: const Icon(Icons.arrow_back),
          onPressed: () => setState(() => cartOpen = false)) : Padding(
          padding: const EdgeInsets.all(8),
          child: TandoBrandLogo(admin: admin, size: 40),
        ),
        title: Text(cartOpen ? 'Giỏ hàng' : admin ? 'Tân Đô Sales' : 'Tân Đô Order', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          NotificationBell(key: ValueKey(widget.account.id), api: widget.api, account: widget.account,
            token: widget.token, sessionError: widget.sessionError, openOrder: openNotifiedOrder),
          if (admin) ...[
            if (widget.checkUpdate != null)
              IconButton(tooltip: 'Kiểm tra cập nhật', icon: const Icon(Icons.system_update_outlined),
                onPressed: widget.checkUpdate),
            IconButton(tooltip: 'Đăng xuất', icon: const Icon(Icons.logout), onPressed: widget.logout),
          ] else ...[
            ContactButton(api: widget.api, token: widget.token, sessionError: widget.sessionError),
            IconButton(tooltip: 'Giỏ hàng', icon: const Icon(Icons.shopping_cart_outlined),
              onPressed: cartOpen ? null : openCart),
          ],
        ],
      ),
      body: Column(
        children: [
          if (widget.updatePanel != null)
            Flexible(child: SingleChildScrollView(child: widget.updatePanel!)),
          Expanded(
            child: admin
                ? LazyPageStack(index:selected,pages:[
                    AdminOrdersPanel(client:AdminOrderClient(widget.api,widget.token),sessionError:widget.sessionError,
                      overview:true,openOrders:openOrders,overviewHeader:SalesOverviewCard(client:AdminOrderClient(widget.api,widget.token),
                        sessionError:widget.sessionError)),
                    AdminOrdersTabs(key:ValueKey('admin-orders:$orderSerial'),client:AdminOrderClient(widget.api,widget.token),
                      sessionError:widget.sessionError,initialOrderId:targetOrderId),
                    AdminCrmPanel(client:AdminOrderClient(widget.api,widget.token),sessionError:widget.sessionError,openOrder:openNotifiedOrder),
                    CatalogPanel(admin:true,api:widget.api,token:widget.token,sessionError:widget.sessionError),
                    ListView(padding:const EdgeInsets.all(12),children:[
                      Text(widget.account.email),const Text('Quản trị viên'),
                      ContactSettings(api:widget.api,token:widget.token,sessionError:widget.sessionError),
                      OutlinedButton(onPressed:widget.logout,child:const Text('Đăng xuất')),
                    ]),
                  ])
                : cartOpen
                ? CartPanel(client: ordering, sessionError: widget.sessionError,
                    openAccount: openAccount, openOrders: openOrders)
                : selected == 3
                ? CustomerOrdersTabs(key: ValueKey('customer:$orderSerial'), client: ordering, sessionError: widget.sessionError,
                    openCart: openCart, initialOrderId: targetOrderId)
                : selected == accountIndex
                ? AccountPanel(account: widget.account, token: widget.token,
                        api: widget.api, logout: widget.logout, sessionError: widget.sessionError,
                        checkUpdate: widget.checkUpdate)
                : selected == productsIndex || selected == 2
                ? CatalogPanel(key: ValueKey('catalog:$selected'), admin: false, quick: selected == 2, api: widget.api, token: widget.token,
                    sessionError: widget.sessionError, onAdd: (items) async {
                      await ordering.add(items);
                      if (context.mounted) {
                        tandoToast(context, 'Đã thêm vào giỏ hàng.');
                      }
                    })
                : Center(child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(tabs[selected].$2, size: 48),
                        const SizedBox(height: 16),
                        Text(tabs[selected].$1, style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: 8),
                        const Text(
                          'Chức năng này sẽ được triển khai theo kế hoạch V1.0.',
                          textAlign: TextAlign.center,
                        ),
                        if (!admin && selected == 0) FilledButton(
                          onPressed: () => setState(() => selected = productsIndex),
                          child: const Text('Xem sản phẩm'),
                        ),
                      ],
                    ),
                  )),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) {
          HapticFeedback.selectionClick();
          setState(() { selected = index; cartOpen = false; targetOrderId = null; });
        },
        destinations: [
          for (var i = 0; i < tabs.length; i++)
            NavigationDestination(icon: AnimatedScale(scale: selected == i ? 1.12 : 1,
              duration: const Duration(milliseconds: 160), child: Icon(tabs[i].$2)), label: tabs[i].$1),
        ],
      ),
    );
  }
}
