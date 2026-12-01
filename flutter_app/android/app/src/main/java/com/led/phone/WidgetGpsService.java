package com.led.phone;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.location.*;
import android.media.*;
import android.os.*;
import org.json.*;
import java.io.*;
import java.util.*;

public class WidgetGpsService extends Service {
    private static final String CHANNEL = "desktop_gps_announcement";
    private static final int NOTIFICATION_ID = 14;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final ArrayList<StopPoint> stops = new ArrayList<>();
    private final ArrayList<String> audioQueue = new ArrayList<>();
    private LocationManager locationManager;
    private LocationListener locationListener;
    private MediaPlayer player;
    private JSONObject companyAudio;
    private JSONObject lihaoAudio;
    private JSONObject audioAliases;
    private String lastAnnouncedKey = "";
    private boolean running;
    private int audioIndex;

    private static final class StopPoint {
        final String company, route, name, stopId;
        final double latitude, longitude;
        StopPoint(String company, String route, String name, String stopId, double latitude, double longitude) {
            this.company = company; this.route = route; this.name = name; this.stopId = stopId;
            this.latitude = latitude; this.longitude = longitude;
        }
    }

    @Override public void onCreate() {
        super.onCreate();
        NotificationManager manager = getSystemService(NotificationManager.class);
        manager.createNotificationChannel(new NotificationChannel(CHANNEL, "GPS 站名播報", NotificationManager.IMPORTANCE_LOW));
        locationManager = (LocationManager) getSystemService(LOCATION_SERVICE);
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        String action = intent == null ? "" : intent.getAction();
        if ("stop".equals(action)) {
            stopTracking("GPS 播報已停止");
            stopForeground(STOP_FOREGROUND_REMOVE);
            stopSelf();
            return START_NOT_STICKY;
        }
        if (running) {
            stopTracking("GPS 播報已停止");
            stopForeground(STOP_FOREGROUND_REMOVE);
            stopSelf();
            return START_NOT_STICKY;
        }
        if (!hasLocationPermission()) {
            publish(false, "尚未取得站牌位置", "請先開啟 APP 並允許定位權限");
            stopSelf();
            return START_NOT_STICKY;
        }
        try {
            startInForeground();
            loadData();
            beginLocationUpdates();
            running = true;
            publish(true, "正在取得 GPS 位置…", "定位啟動中");
        } catch (SecurityException e) {
            publish(false, "尚未取得站牌位置", "請先開啟 APP 並允許定位權限");
            stopForeground(STOP_FOREGROUND_REMOVE);
            stopSelf();
        } catch (Exception e) {
            publish(false, "尚未取得站牌位置", "GPS 啟動失敗，請確認定位服務已開啟");
            stopForeground(STOP_FOREGROUND_REMOVE);
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    private void startInForeground() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification("GPS 定位準備中"), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
        } else {
            startForeground(NOTIFICATION_ID, notification("GPS 定位準備中"));
        }
    }

    private Notification notification(String text) {
        Intent open = new Intent(this, PhoneActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent openApp = PendingIntent.getActivity(this, 91, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Builder(this, CHANNEL)
                .setSmallIcon(android.R.drawable.ic_menu_mylocation)
                .setContentTitle("公車報站&導乘 · GPS 播報")
                .setContentText(text)
                .setContentIntent(openApp)
                .setOngoing(running)
                .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_pause, "停止 GPS", BusWidget.gpsCommand(this, "stop")).build())
                .build();
    }

    private boolean hasLocationPermission() {
        return checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
                || checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    private JSONObject readJson(String path) throws Exception {
        try (InputStream input = openAsset(path);
             ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[16384]; int size;
            while ((size = input.read(buffer)) != -1) output.write(buffer, 0, size);
            return new JSONObject(output.toString("UTF-8"));
        }
    }

    private void loadData() throws Exception {
        if (!stops.isEmpty()) return;
        JSONObject gps = readJson("phone/gps_stops.json");
        companyAudio = gps.optJSONObject("audio");
        lihaoAudio = readJson("phone/audio.json");
        try {
            audioAliases = readJson("phone/audio_aliases.json");
        } catch (IOException ignored) {
            audioAliases = null;
        }
        JSONArray routes = gps.getJSONArray("routes");
        for (int i = 0; i < routes.length(); i++) {
            JSONObject route = routes.getJSONObject(i);
            String company = route.optString("company", "");
            String label = route.optString("label", "");
            JSONObject directions = route.optJSONObject("directions");
            if (directions == null) continue;
            Iterator<String> ways = directions.keys();
            while (ways.hasNext()) {
                JSONArray stations = directions.getJSONObject(ways.next()).optJSONArray("stations");
                if (stations == null) continue;
                for (int j = 0; j < stations.length(); j++) {
                    JSONObject station = stations.optJSONObject(j);
                    if (station == null || !station.has("lat") || !station.has("lon")) continue;
                    stops.add(new StopPoint(company, label, station.optString("name", "站牌"),
                            station.optString("stopId", station.optString("name", "")),
                            station.optDouble("lat", Double.NaN), station.optDouble("lon", Double.NaN)));
                }
            }
        }
        if (stops.isEmpty()) throw new IOException("GPS 站牌資料是空的");
    }

    private void beginLocationUpdates() throws Exception {
        locationListener = new LocationListener() {
            @Override public void onLocationChanged(Location location) { updateNearest(location); }
            @Override public void onProviderEnabled(String provider) {}
            @Override public void onProviderDisabled(String provider) {}
            @Override public void onStatusChanged(String provider, int status, Bundle extras) {}
        };
        boolean requested = false;
        String[] providers = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
                ? new String[]{LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER}
                : new String[]{LocationManager.NETWORK_PROVIDER};
        for (String provider : providers) {
            if (locationManager.isProviderEnabled(provider)) {
                locationManager.requestLocationUpdates(provider, 2000L, 0f, locationListener, Looper.getMainLooper());
                requested = true;
            }
        }
        if (!requested) throw new IOException("定位服務未開啟");
    }

    private void updateNearest(Location location) {
        if (!running || location == null || (location.hasAccuracy() && location.getAccuracy() > 250f)) return;
        StopPoint nearest = null;
        float bestDistance = Float.MAX_VALUE;
        float[] result = new float[1];
        for (StopPoint point : stops) {
            Location.distanceBetween(location.getLatitude(), location.getLongitude(), point.latitude, point.longitude, result);
            if (result[0] < bestDistance) { bestDistance = result[0]; nearest = point; }
        }
        if (nearest == null) return;

        boolean inside = bestDistance <= 100f;
        String stationKey = nearest.company + "/" + nearest.stopId;
        if (!inside && bestDistance > 150f) lastAnnouncedKey = "";
        String message = nearest.route + " · " + (int) bestDistance + " 公尺";
        String status = inside ? "100 公尺內 · 正在偵測站牌" : "最近站牌 · 尚未進入 100 公尺";
        if (inside && !stationKey.equals(lastAnnouncedKey) && audioQueue.isEmpty()) {
            lastAnnouncedKey = stationKey;
            if (!queueStationAnnouncement(nearest)) status = "此站沒有可用音檔，僅顯示站名";
            else { status = "即將抵達 " + nearest.name; playNextClip(); }
        }
        publish(true, nearest.name, message + " · " + status);
        updateNotification(message);
    }

    private boolean queueStationAnnouncement(StopPoint stop) {
        audioQueue.clear(); audioIndex = 0;
        JSONObject index = companyAudio == null ? null : companyAudio.optJSONObject(stop.company);
        JSONObject languages = lookup(index, stop.name);
        String stopAudio = null;
        if (languages != null) {
            String source = languages.optString("zh", "");
            if (!source.isEmpty()) {
                String[] parts = source.split("/");
                String filename = parts.length == 3 && "stations".equals(parts[0])
                        ? "audio/" + parts[1] + "_" + parts[2] : "audio/" + source;
                String companyAsset = "phone/company_resources/" + stop.company + "/" + filename;
                if (assetExists(companyAsset)) stopAudio = companyAsset;
            }
        }
        if (stopAudio == null) {
            String lihao = lookupLihao(stop.name);
            if (lihao != null && assetExists("phone/audio/" + lihao)) stopAudio = "phone/audio/" + lihao;
        }
        if (stopAudio == null) return false;
        String approaching = "phone/lihao_prompts/approaching.mp3";
        if (assetExists(approaching)) audioQueue.add(approaching);
        audioQueue.add(stopAudio);
        return true;
    }

    private JSONObject lookup(JSONObject index, String station) {
        if (index == null) return null;
        JSONObject exact = index.optJSONObject(station);
        if (exact != null) return exact;
        String target = normalize(station); JSONObject found = null;
        Iterator<String> keys = index.keys();
        while (keys.hasNext()) {
            String key = keys.next();
            if (target.equals(normalize(key))) {
                if (found != null) return null;
                found = index.optJSONObject(key);
            }
        }
        return found;
    }

    private String lookupLihao(String station) {
        if (lihaoAudio == null) return null;
        String exact = lihaoAudio.optString(station, "");
        if (!exact.isEmpty()) return exact;
        String target = normalize(station), found = null;
        Iterator<String> keys = lihaoAudio.keys();
        while (keys.hasNext()) {
            String key = keys.next();
            if (target.equals(normalize(key))) {
                if (found != null) return null;
                found = lihaoAudio.optString(key, null);
            }
        }
        return found;
    }

    private String normalize(String value) {
        return value.replace('台', '臺').replaceAll("[\\s　（）()\\[\\]【】\\-—–·．。，、,./／]", "").toLowerCase(Locale.ROOT);
    }

    private boolean assetExists(String path) {
        try (InputStream ignored = openAsset(path)) { return true; }
        catch (Exception e) { return false; }
    }

    private InputStream openAsset(String path) throws IOException {
        if (audioAliases != null) path = audioAliases.optString(path, path);
        try { return getAssets().open("flutter_assets/assets/" + path); }
        catch (IOException e) {
            String legacyPath = path.startsWith("phone/") ? path.substring(6) : path;
            return getAssets().open(legacyPath);
        }
    }

    private void playNextClip() {
        if (!running || audioIndex >= audioQueue.size()) {
            audioQueue.clear(); audioIndex = 0; releasePlayer(); return;
        }
        String assetPath = audioQueue.get(audioIndex++);
        try {
            File local = new File(getCacheDir(), "gps-widget-audio-" + audioIndex + ".mp3");
            try (InputStream input = openAsset(assetPath);
                 FileOutputStream output = new FileOutputStream(local)) {
                byte[] buffer = new byte[8192]; int count;
                while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
            }
            releasePlayer();
            player = new MediaPlayer();
            player.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build());
            player.setDataSource(local.getAbsolutePath());
            player.setOnCompletionListener(p -> playNextClip());
            player.setOnErrorListener((p, what, extra) -> {
                audioQueue.clear(); audioIndex = 0; releasePlayer(); return true;
            });
            player.setOnPreparedListener(MediaPlayer::start);
            player.prepareAsync();
        } catch (Exception e) { audioQueue.clear(); audioIndex = 0; releasePlayer(); }
    }

    private void releasePlayer() {
        if (player != null) { try { player.release(); } catch (Exception ignored) {} player = null; }
    }

    private void updateNotification(String text) {
        if (running) getSystemService(NotificationManager.class).notify(NOTIFICATION_ID, notification(text));
    }

    private void publish(boolean active, String station, String status) {
        BusWidget.gpsState(this).edit().putBoolean("active", active).putString("station", station)
                .putString("status", status).apply();
        BusWidget.refresh(this);
    }

    private void stopTracking(String status) {
        running = false;
        if (locationManager != null && locationListener != null) {
            try { locationManager.removeUpdates(locationListener); } catch (Exception ignored) {}
        }
        locationListener = null;
        handler.removeCallbacksAndMessages(null);
        audioQueue.clear(); releasePlayer();
        publish(false, BusWidget.gpsState(this).getString("station", "尚未取得站牌位置"), status);
    }

    @Override public void onDestroy() {
        if (running) stopTracking("GPS 播報已停止");
        else releasePlayer();
        super.onDestroy();
    }

    @Override public android.os.IBinder onBind(Intent intent) { return null; }
}
