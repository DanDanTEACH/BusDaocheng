package com.led.phone;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.widget.RemoteViews;
import java.io.*;

public class BusWidget extends AppWidgetProvider {
    static final String ACTION_TOGGLE_GPS = "com.led.phone.WIDGET_TOGGLE_GPS";

    static int resource(Context context, String name, String type) {
        return context.getResources().getIdentifier(name, type, context.getPackageName());
    }

    static String read(Context context, String path) throws Exception {
        try (InputStream input = context.getAssets().open(path); ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[8192]; int count;
            while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
            return output.toString("UTF-8");
        }
    }

    static SharedPreferences gpsState(Context context) {
        return context.getSharedPreferences("desktopGpsPlayback", 0);
    }

    static PendingIntent gpsCommand(Context context, String action) {
        Intent intent = new Intent(context, WidgetGpsService.class).setAction(action);
        return PendingIntent.getForegroundService(context, action.hashCode(), intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context, BusWidget.class));
        if (ids.length == 0) return;

        SharedPreferences state = gpsState(context);
        boolean active = state.getBoolean("active", false);
        RemoteViews view = new RemoteViews(context.getPackageName(), resource(context, "bus_widget", "layout"));
        view.setTextViewText(resource(context, "widget_route", "id"), "GPS 位置報站");
        view.setTextViewText(resource(context, "widget_station", "id"),
                state.getString("station", "尚未取得站牌位置"));
        view.setTextViewText(resource(context, "widget_status", "id"),
                state.getString("status", "啟動 GPS 後自動播報附近站名"));
        view.setTextViewText(resource(context, "widget_auto", "id"), active ? "停止 GPS 播報" : "開始 GPS 播報");
        view.setOnClickPendingIntent(resource(context, "widget_auto", "id"),
                gpsCommand(context, ACTION_TOGGLE_GPS));

        Intent openApp = new Intent(context, PhoneActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        view.setOnClickPendingIntent(resource(context, "widget_route", "id"),
                PendingIntent.getActivity(context, 90, openApp,
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        manager.updateAppWidget(ids, view);
    }

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        refresh(context);
    }

    @Override public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        if (AppWidgetManager.ACTION_APPWIDGET_UPDATE.equals(intent.getAction())) refresh(context);
    }

    @Override public void onDisabled(Context context) {
        context.stopService(new Intent(context, WidgetGpsService.class));
    }
}
