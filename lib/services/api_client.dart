import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// 统一 HTTP 客户端：东财多域名轮询 + 统一超时/请求头，规避单域名限流。
///
/// 东财免费接口单域名直连频繁触发风控限流，改为域名轮询后首个成功即返回，
/// 全部失败返回 null（调用方走降级/空数据逻辑）。
class ApiClient {
  ApiClient._();

  /// 实时行情域名（不含 delay 节点，保证价格实时）
  static const realtimeHosts = [
    'push2.eastmoney.com',
    '53.push2.eastmoney.com',
  ];

  /// 历史数据域名（K 线 / 资金流历史）
  static const historyHosts = [
    'push2his.eastmoney.com',
    '53.push2.eastmoney.com',
    'push2.eastmoney.com',
  ];

  /// 资金流 / 板块排行可用域名（含 delay 节点，行业资金流沿用原配置）
  static const flowHosts = [
    'push2delay.eastmoney.com',
    '53.push2.eastmoney.com',
    'push2his.eastmoney.com',
    'push2.eastmoney.com',
  ];

  static const Duration _defaultTimeout = Duration(seconds: 10);

  /// 东财 GET：按 [hosts] 依次轮询，首个 200 返回；全部失败返回 null。
  /// [hosts] 为空时按 URL 自动选择（push2his → [historyHosts]，否则 → [realtimeHosts]）。
  static Future<http.Response?> eastmoneyGet(
    String url, {
    List<String>? hosts,
    Duration timeout = _defaultTimeout,
  }) async {
    final effective = hosts ??
        (url.contains('push2his.') ? historyHosts : realtimeHosts);
    for (final host in effective) {
      try {
        final resp = await http
            .get(Uri.parse(_swapHost(url, host)),
                headers: const {'Referer': 'https://data.eastmoney.com/'})
            .timeout(timeout);
        if (resp.statusCode == 200) return resp;
      } catch (e) {
        debugPrint('[ApiClient] $host 失败: $e');
      }
    }
    return null;
  }

  /// 新浪 GET（需 Referer 校验）
  static Future<http.Response?> sinaGet(
    String url, {
    Duration timeout = _defaultTimeout,
  }) async {
    try {
      return await http
          .get(Uri.parse(url),
              headers: const {'Referer': 'https://finance.sina.com.cn'})
          .timeout(timeout);
    } catch (e) {
      debugPrint('[ApiClient] 新浪请求失败: $e');
      return null;
    }
  }

  /// 把 URL 中的东财域名替换为 [host]
  static String _swapHost(String url, String host) {
    if (url.contains('push2his.eastmoney.com')) {
      return url.replaceFirst('push2his.eastmoney.com', host);
    }
    return url.replaceFirst('push2.eastmoney.com', host);
  }
}
