import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'services/data_service.dart';
import 'services/trading_service.dart';
import 'services/alert_service.dart';
import 'services/market_pulse.dart';
import 'services/background_service.dart';
import 'services/money_flow_service.dart';
import 'services/industry_flow_service.dart';
import 'services/background_task.dart';
import 'services/system_wakeup.dart';
import 'screens/home_screen.dart';
import 'screens/market_detail_screen.dart';
import 'screens/discovery_screen.dart';
import 'screens/strategy_screen.dart';
import 'screens/portfolio_screen.dart';
import 'screens/trade_screen.dart';
import 'screens/factor_screen.dart';
import 'screens/ai_strategy_screen.dart';
import 'screens/money_flow_screen.dart';
import 'screens/industry_flow_screen.dart';
import 'screens/settings_screen.dart';
import 'widgets/background_layer.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 后台监控初始化：前台服务配置 + 系统定时任务兑底 + 通知渠道
  initBackgroundMonitor();
  SystemWakeup.init();
  initNotifications();
  runApp(const ETFQuantApp());
}

class ETFQuantApp extends StatelessWidget {
  const ETFQuantApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => DataService()..loadCustomPool()),
        ChangeNotifierProvider(create: (_) => TradingService()..load()),
        ChangeNotifierProvider(create: (_) => AlertService()..load()),
        // 自定义背景（图片/毛玻璃/透明度）
        ChangeNotifierProvider(create: (_) => BackgroundService()),
        // 资金流向（大盘指数 + 自选池）
        ChangeNotifierProvider(create: (_) => MoneyFlowService()),
        // 行业资金流分析
        ChangeNotifierProvider(create: (_) => IndustryFlowService()),
        // 全局行情轮询引擎：交易时段自动刷新 + 驱动预警检测
        ChangeNotifierProvider(
          create: (ctx) => MarketPulse(
            dataService: ctx.read<DataService>(),
            alertService: ctx.read<AlertService>(),
            tradingService: ctx.read<TradingService>(),
          )..start(),
        ),
      ],
      child: Consumer<BackgroundService>(
        builder: (context, bg, _) {
          // 启用自定义背景图时页面背景透明，露出背景层
          final transparent = bg.hasImage;
          return MaterialApp(
            title: 'ETF 量化交易',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(transparentBg: transparent),
            darkTheme: AppTheme.dark(transparentBg: transparent),
            themeMode: ThemeMode.system,
            routes: {
              '/trade': (_) => const TradeScreen(),
              '/settings': (_) => const SettingsScreen(),
            },
            home: const MainNavigation(),
          );
        },
      ),
    );
  }
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> with WidgetsBindingObserver {
  int _currentIndex = 0;
  bool _alertShown = false;
  bool _signalShown = false;

  final List<Widget> _screens = const [
    HomeScreen(),
    _MarketHub(),
    _StrategyHub(),
    _PortfolioHub(),
    DiscoveryScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final pulse = context.read<MarketPulse>();
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        pulse.pause();
        break;
      case AppLifecycleState.resumed:
        pulse.resume();
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    // 全局预警触发提醒：监听最近触发并弹出提示（仅一次）
    final alertService = context.watch<AlertService>();
    final triggered = alertService.lastTriggered;
    if (triggered != null && !_alertShown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _alertShown = true;
        alertService.consumeTriggered();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '🔔 预警触发：${triggered.name} 价格已'
              '${triggered.condition == 'above' ? "达到" : "跌至"} '
              '${triggered.targetPrice.toStringAsFixed(3)}',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      });
    }

    // AI 买卖点信号预警：监听信号消息并弹出提示（仅一次）
    final signals = alertService.lastSignals;
    if (signals.isNotEmpty && !_signalShown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _signalShown = true;
        alertService.consumeSignals();
        for (final msg in signals) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), duration: const Duration(seconds: 4)),
          );
        }
      });
    }

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const BackgroundLayer(),
          IndexedStack(index: _currentIndex, children: _screens),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: '首页'),
          NavigationDestination(icon: Icon(Icons.candlestick_chart), label: '行情'),
          NavigationDestination(icon: Icon(Icons.analytics), label: '策略'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet), label: '组合'),
          NavigationDestination(icon: Icon(Icons.explore), label: '发现'),
        ],
      ),
    );
  }
}

// ===========================================================================
// 行情 Hub：自选行情 / 资金流 / 行业资金分析（二级 Tab）
// ===========================================================================
class _MarketHub extends StatelessWidget {
  const _MarketHub();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('行情'),
          toolbarHeight: 44,
          bottom: const TabBar(
            tabs: [
              Tab(text: '自选行情'),
              Tab(text: '资金流向'),
              Tab(text: '行业资金'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _EtfMarketList(),
            MoneyFlowScreen(),
            IndustryFlowScreen(),
          ],
        ),
      ),
    );
  }
}

/// 自选 ETF 行情列表（点击进入单只详情）
class _EtfMarketList extends StatefulWidget {
  const _EtfMarketList();
  @override
  State<_EtfMarketList> createState() => _EtfMarketListState();
}

class _EtfMarketListState extends State<_EtfMarketList> {
  @override
  Widget build(BuildContext context) {
    final ds = context.watch<DataService>();
    final pool = ds.pool;
    return RefreshIndicator(
      onRefresh: () async {
        final codes = pool.map((e) => e.code).toList();
        await ds.fetchBatchRealtime(codes);
      },
      child: ListView.builder(
        padding: const EdgeInsets.all(14),
        itemCount: pool.length,
        itemBuilder: (context, i) {
          final e = pool[i];
          final rt = ds.getCachedRealtime(e.code);
          final up = rt != null && rt.changePct >= 0;
          final color = up ? AppTheme.upColor : AppTheme.downColor;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      MarketDetailScreen(code: e.code, name: e.name),
                ),
              ),
              title: Text(e.name,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Text(e.code,
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(rt?.price.toStringAsFixed(3) ?? '--',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: color)),
                  Text('${rt?.changePct.toStringAsFixed(2) ?? '--'}%',
                      style: TextStyle(fontSize: 11, color: color)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ===========================================================================
// 策略 Hub：策略回测 / 因子分析 / AI 策略（二级 Tab）
// ===========================================================================
class _StrategyHub extends StatelessWidget {
  const _StrategyHub();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('策略'),
          toolbarHeight: 44,
          bottom: const TabBar(
            tabs: [
              Tab(text: '策略回测'),
              Tab(text: '因子分析'),
              Tab(text: 'AI 策略'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            StrategyScreen(),
            FactorScreen(),
            AIStrategyScreen(),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 组合 Hub：组合管理 / 交易中心（二级 Tab）
// ===========================================================================
class _PortfolioHub extends StatelessWidget {
  const _PortfolioHub();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('组合'),
          toolbarHeight: 44,
          bottom: const TabBar(
            tabs: [
              Tab(text: '组合'),
              Tab(text: '交易'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            PortfolioScreen(),
            TradeScreen(embedded: true),
          ],
        ),
      ),
    );
  }
}
