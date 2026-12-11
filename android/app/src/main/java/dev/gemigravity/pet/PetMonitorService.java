package dev.gemigravity.pet;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.IBinder;
import androidx.annotation.Nullable;
import androidx.core.app.NotificationCompat;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;

public class PetMonitorService extends Service {
    public static final String CH_SERVICE = "gemigravity_bg";
    public static final String CH_ALERTS = "gemigravity_alerts";
    private static final int FG_ID = 10;
    public static final int APPROVAL_NOTIF_ID = 20;
    private static final int DONE_NOTIF_ID = 30;

    private volatile boolean running = true;
    private String lastApprovalId = "";
    private String lastHappyLabel = "";

    @Override
    public void onCreate() {
        super.onCreate();
        createChannels();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        Intent openIntent = new Intent(this, MainActivity.class);
        PendingIntent pi = PendingIntent.getActivity(this, 0, openIntent, PendingIntent.FLAG_IMMUTABLE);

        Notification fg = new NotificationCompat.Builder(this, CH_SERVICE)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("GemiGravity Pet")
            .setContentText("Conectado ao seu computador")
            .setContentIntent(pi)
            .setOngoing(true)
            .setSilent(true)
            .build();
        startForeground(FG_ID, fg);

        new Thread(this::pollLoop, "GemiGravityPoll").start();
        return START_STICKY;
    }

    private void createChannels() {
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationManager nm = getSystemService(NotificationManager.class);
            if (nm == null) return;
            NotificationChannel bg = new NotificationChannel(CH_SERVICE, "Conexão em segundo plano", NotificationManager.IMPORTANCE_LOW);
            NotificationChannel alerts = new NotificationChannel(CH_ALERTS, "Autorizações e Tarefas Concluídas", NotificationManager.IMPORTANCE_HIGH);
            nm.createNotificationChannel(bg);
            nm.createNotificationChannel(alerts);
        }
    }

    private void pollLoop() {
        while (running) {
            try {
                SharedPreferences prefs = getSharedPreferences(MainActivity.PREFS, MODE_PRIVATE);
                String baseUrl = prefs.getString(MainActivity.KEY_URL, "").trim();
                String token = prefs.getString(MainActivity.KEY_TOKEN, "").trim();
                if (!baseUrl.isEmpty() && !token.isEmpty()) {
                    checkStatus(baseUrl, token);
                }
            } catch (Exception ignored) {}
            try { Thread.sleep(2500); } catch (InterruptedException ignored) { break; }
        }
    }

    private void checkStatus(String baseUrl, String token) throws Exception {
        String cleanBase = baseUrl.endsWith("/") ? baseUrl.substring(0, baseUrl.length() - 1) : baseUrl;
        URL url = new URL(cleanBase + "/api/status?token=" + URLEncoder.encode(token, "UTF-8"));
        HttpURLConnection conn = (HttpURLConnection) url.openConnection();
        conn.setConnectTimeout(2000);
        conn.setReadTimeout(2000);
        conn.setRequestProperty("X-Pet-Token", token);
        if (conn.getResponseCode() != 200) {
            conn.disconnect();
            return;
        }
        StringBuilder sb = new StringBuilder();
        try (BufferedReader br = new BufferedReader(new InputStreamReader(conn.getInputStream(), StandardCharsets.UTF_8))) {
            String line;
            while ((line = br.readLine()) != null) sb.append(line);
        }
        conn.disconnect();

        JSONObject data = new JSONObject(sb.toString());
        String state = data.optString("state", "idle");
        String label = data.optString("label", "");
        String userName = data.optString("userName", "");

        if (data.has("pendingApproval") && !data.isNull("pendingApproval")) {
            JSONObject ap = data.getJSONObject("pendingApproval");
            String reqId = ap.optString("requestId", "");
            if (!reqId.isEmpty() && !reqId.equals(lastApprovalId)) {
                lastApprovalId = reqId;
                showApprovalNotification(reqId, ap.optString("tool", ""), ap.optString("detail", ""), userName);
            }
        } else {
            lastApprovalId = "";
        }

        if ("happy".equals(state) && !label.isEmpty() && !label.equals(lastHappyLabel)) {
            lastHappyLabel = label;
            showCompletionNotification(label);
        } else if (!"happy".equals(state)) {
            lastHappyLabel = "";
        }
    }

    private void showApprovalNotification(String reqId, String tool, String detail, String userName) {
        NotificationManager nm = getSystemService(NotificationManager.class);
        if (nm == null) return;

        Intent allowIntent = new Intent(this, ApprovalActionReceiver.class);
        allowIntent.putExtra("requestId", reqId);
        allowIntent.putExtra("decision", "allow");
        PendingIntent allowPi = PendingIntent.getBroadcast(this, 101, allowIntent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);

        Intent denyIntent = new Intent(this, ApprovalActionReceiver.class);
        denyIntent.putExtra("requestId", reqId);
        denyIntent.putExtra("decision", "deny");
        PendingIntent denyPi = PendingIntent.getBroadcast(this, 102, denyIntent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);

        Intent openIntent = new Intent(this, MainActivity.class);
        PendingIntent openPi = PendingIntent.getActivity(this, 103, openIntent, PendingIntent.FLAG_IMMUTABLE);

        String title = userName.isEmpty() ? "Preciso da sua autorização" : userName + ", preciso da sua autorização";
        Notification n = new NotificationCompat.Builder(this, CH_ALERTS)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(detail.isEmpty() ? tool : detail)
            .setStyle(new NotificationCompat.BigTextStyle().bigText(tool + "\n" + detail))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .addAction(0, "Autorizar", allowPi)
            .addAction(0, "Negar", denyPi)
            .build();
        nm.notify(APPROVAL_NOTIF_ID, n);
    }

    private void showCompletionNotification(String message) {
        NotificationManager nm = getSystemService(NotificationManager.class);
        if (nm == null) return;
        Intent openIntent = new Intent(this, MainActivity.class);
        PendingIntent openPi = PendingIntent.getActivity(this, 104, openIntent, PendingIntent.FLAG_IMMUTABLE);

        Notification n = new NotificationCompat.Builder(this, CH_ALERTS)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Tarefa concluída")
            .setContentText(message)
            .setStyle(new NotificationCompat.BigTextStyle().bigText(message))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .build();
        nm.notify(DONE_NOTIF_ID, n);
    }

    @Override
    public void onDestroy() {
        running = false;
        super.onDestroy();
    }

    @Nullable
    @Override
    public IBinder onBind(Intent intent) { return null; }
}
