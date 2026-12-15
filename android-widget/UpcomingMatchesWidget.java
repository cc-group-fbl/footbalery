package ru.footbalery.app;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;

public class UpcomingMatchesWidget extends AppWidgetProvider {
    private static final String SUPABASE_URL = "https://qyarjovuxthzxfaksapp.supabase.co";
    private static final String SUPABASE_KEY = "sb_publishable_p5db1Dw-6yLoqXmB-1UoEg_hKHniYW5";
    private static final String ACTION_REFRESH = "ru.footbalery.app.widget.REFRESH";

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        for (int id : ids) showLoading(context, manager, id);
        refreshAll(context);
    }

    @Override public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        if (ACTION_REFRESH.equals(intent.getAction())) refreshAll(context);
    }

    private void refreshAll(Context context) {
        new Thread(() -> {
            String[] lines;
            try {
                lines = loadUpcomingMatches();
            } catch (Exception error) {
                lines = new String[]{"Не удалось обновить расписание", "Нажмите ↻ для повтора"};
            }
            final String first = lines.length > 0 ? lines[0] : "Ближайших матчей пока нет";
            final String second = lines.length > 1 ? lines[1] : "";
            AppWidgetManager manager = AppWidgetManager.getInstance(context);
            int[] ids = manager.getAppWidgetIds(new ComponentName(context, UpcomingMatchesWidget.class));
            for (int id : ids) render(context, manager, id, first, second);
        }).start();
    }

    private String[] loadUpcomingMatches() throws Exception {
        String today = new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date());
        Uri uri = Uri.parse(SUPABASE_URL + "/rest/v1/schedule_events").buildUpon()
            .appendQueryParameter("select", "title,event_date,event_time,location")
            .appendQueryParameter("type", "eq.match")
            .appendQueryParameter("event_date", "gte." + today)
            .appendQueryParameter("order", "event_date.asc,event_time.asc")
            .appendQueryParameter("limit", "2").build();
        HttpURLConnection connection = (HttpURLConnection) new URL(uri.toString()).openConnection();
        connection.setRequestMethod("GET");
        connection.setConnectTimeout(12000);
        connection.setReadTimeout(12000);
        connection.setRequestProperty("apikey", SUPABASE_KEY);
        connection.setRequestProperty("Authorization", "Bearer " + SUPABASE_KEY);
        connection.setRequestProperty("Accept", "application/json");
        try {
            int status = connection.getResponseCode();
            InputStream stream = status >= 200 && status < 300 ? connection.getInputStream() : connection.getErrorStream();
            StringBuilder body = new StringBuilder();
            try (BufferedReader reader = new BufferedReader(new InputStreamReader(stream, "UTF-8"))) {
                String line;
                while ((line = reader.readLine()) != null) body.append(line);
            }
            if (status < 200 || status >= 300) throw new Exception("Supabase HTTP " + status);
            JSONArray rows = new JSONArray(body.toString());
            String[] result = new String[Math.min(rows.length(), 2)];
            for (int i = 0; i < result.length; i++) {
                JSONObject row = rows.getJSONObject(i);
                String date = formatDate(row.optString("event_date", ""));
                String time = row.optString("event_time", "");
                String title = row.optString("title", "Матч");
                String place = row.optString("location", "");
                StringBuilder text = new StringBuilder("⚽ ").append(title).append("\n").append(date);
                if (!time.isEmpty() && !"null".equals(time)) text.append(" · ").append(time.substring(0, Math.min(5, time.length())));
                if (!place.isEmpty() && !"null".equals(place)) text.append("\n").append(place);
                result[i] = text.toString();
            }
            return result;
        } finally {
            connection.disconnect();
        }
    }

    private String formatDate(String raw) {
        try {
            String datePart = raw.length() >= 10 ? raw.substring(0, 10) : raw;
            Date date = new SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(datePart);
            return new SimpleDateFormat("dd.MM.yyyy", new Locale("ru")).format(date);
        } catch (Exception ignored) { return raw; }
    }

    private void showLoading(Context context, AppWidgetManager manager, int id) {
        render(context, manager, id, "Загружаем ближайшие матчи…", "Обновление может занять несколько секунд");
    }

    private void render(Context context, AppWidgetManager manager, int id, String first, String second) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.widget_upcoming_matches);
        views.setTextViewText(R.id.widget_match_one, first);
        views.setTextViewText(R.id.widget_match_two, second);
        Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        if (launch != null) {
            PendingIntent open = PendingIntent.getActivity(context, id, launch, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            views.setOnClickPendingIntent(R.id.widget_root, open);
        }
        Intent refresh = new Intent(context, UpcomingMatchesWidget.class).setAction(ACTION_REFRESH);
        PendingIntent refreshPending = PendingIntent.getBroadcast(context, id + 10000, refresh, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        views.setOnClickPendingIntent(R.id.widget_refresh, refreshPending);
        manager.updateAppWidget(id, views);
    }
}
