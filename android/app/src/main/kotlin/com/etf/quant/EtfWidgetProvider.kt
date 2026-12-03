package com.etf.quant

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * 桌面小组件：ETF 持仓监控（市值 / 盈亏 / 持仓数 / 更新时间）
 * 数据由 Flutter 侧通过 home_widget 写入 SharedPreferences("HomeWidgetPreferences")
 */
class EtfWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
            val marketValue = prefs.getString("widget_market_value", "¥--") ?: "¥--"
            val pnl = prefs.getString("widget_pnl", "--") ?: "--"
            val nPos = prefs.getString("widget_n_positions", "-") ?: "-"
            val time = prefs.getString("widget_time", "--") ?: "--"

            val views = RemoteViews(context.packageName, R.layout.etf_widget_layout)
            views.setTextViewText(R.id.widget_market_value, marketValue)
            views.setTextViewText(R.id.widget_pnl, pnl)
            views.setTextViewText(R.id.widget_n_positions, "持仓 $nPos 只")
            views.setTextViewText(R.id.widget_time, "更新于 $time")

            // 点击小组件打开 App
            val intent = Intent(context, MainActivity::class.java)
            val pendingIntent = PendingIntent.getActivity(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
