package dev.gemigravity.pet;

import android.app.NotificationManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import org.json.JSONObject;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

public class ApprovalActionReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        String reqId = intent.getStringExtra("requestId");
        String decision = intent.getStringExtra("decision");
        if (reqId == null || decision == null) return;

        NotificationManager nm = context.getSystemService(NotificationManager.class);
        if (nm != null) nm.cancel(PetMonitorService.APPROVAL_NOTIF_ID);

        SharedPreferences prefs = context.getSharedPreferences(MainActivity.PREFS, Context.MODE_PRIVATE);
        String baseUrl = prefs.getString(MainActivity.KEY_URL, "").trim();
        String token = prefs.getString(MainActivity.KEY_TOKEN, "").trim();
        if (baseUrl.isEmpty() || token.isEmpty()) return;

        new Thread(() -> {
            try {
                String cleanBase = baseUrl.endsWith("/") ? baseUrl.substring(0, baseUrl.length() - 1) : baseUrl;
                URL url = new URL(cleanBase + "/api/approval?token=" + URLEncoder.encode(token, "UTF-8"));
                HttpURLConnection conn = (HttpURLConnection) url.openConnection();
                conn.setRequestMethod("POST");
                conn.setDoOutput(true);
                conn.setConnectTimeout(3000);
                conn.setReadTimeout(3000);
                conn.setRequestProperty("Content-Type", "application/json");
                conn.setRequestProperty("X-Pet-Token", token);
                JSONObject body = new JSONObject();
                body.put("requestId", reqId);
                body.put("decision", decision);
                try (OutputStream os = conn.getOutputStream()) {
                    os.write(body.toString().getBytes(StandardCharsets.UTF_8));
                }
                conn.getResponseCode();
                conn.disconnect();
            } catch (Exception ignored) {}
        }).start();
    }
}
