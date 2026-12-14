package dev.gemigravity.pet;

import android.Manifest;
import android.annotation.SuppressLint;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import android.os.Bundle;
import android.speech.RecognizerIntent;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.annotation.Nullable;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;
import org.json.JSONObject;
import java.net.InetAddress;
import java.util.ArrayList;

public class MainActivity extends AppCompatActivity {
    private static final int REQ_VOICE = 1001;
    private static final int REQ_PERMS = 1002;
    public static final String PREFS = "gemigravity_prefs";
    public static final String KEY_URL = "base_url";
    public static final String KEY_TOKEN = "token";

    private WebView webView;
    private NsdManager nsdManager;
    private NsdManager.DiscoveryListener discoveryListener;

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().setStatusBarColor(Color.parseColor("#111318"));
        getWindow().setNavigationBarColor(Color.parseColor("#111318"));

        webView = new WebView(this);
        webView.setBackgroundColor(Color.parseColor("#111318"));
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(true);
        webView.setWebViewClient(new WebViewClient());
        webView.addJavascriptInterface(new PetBridge(), "AndroidPet");
        setContentView(webView);
        webView.loadUrl("file:///android_asset/app.html");

        requestNeededPermissions();
        startMdnsDiscovery();
        maybeStartMonitorService();
    }

    private void requestNeededPermissions() {
        ArrayList<String> perms = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            perms.add(Manifest.permission.POST_NOTIFICATIONS);
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            perms.add(Manifest.permission.RECORD_AUDIO);
        }
        if (!perms.isEmpty()) {
            ActivityCompat.requestPermissions(this, perms.toArray(new String[0]), REQ_PERMS);
        }
    }

    private void maybeStartMonitorService() {
        SharedPreferences prefs = getSharedPreferences(PREFS, MODE_PRIVATE);
        String url = prefs.getString(KEY_URL, "");
        String token = prefs.getString(KEY_TOKEN, "");
        if (!url.isEmpty() && !token.isEmpty()) {
            Intent svc = new Intent(this, PetMonitorService.class);
            if (Build.VERSION.SDK_INT >= 26) {
                startForegroundService(svc);
            } else {
                startService(svc);
            }
        }
    }

    private void startMdnsDiscovery() {
        try {
            nsdManager = (NsdManager) getSystemService(Context.NSD_SERVICE);
            if (nsdManager == null) return;
            discoveryListener = new NsdManager.DiscoveryListener() {
                @Override public void onDiscoveryStarted(String regType) {}
                @Override public void onServiceFound(NsdServiceInfo service) {
                    if (service.getServiceType() != null && service.getServiceType().contains("_gemigravity")) {
                        nsdManager.resolveService(service, new NsdManager.ResolveListener() {
                            @Override public void onResolveFailed(NsdServiceInfo si, int code) {}
                            @Override public void onServiceResolved(NsdServiceInfo si) {
                                InetAddress host = si.getHost();
                                if (host != null && host.getHostAddress() != null) {
                                    String discovered = "http://" + host.getHostAddress() + ":" + si.getPort();
                                    runOnUiThread(() -> webView.evaluateJavascript(
                                        "window.GemiMobile && window.GemiMobile.onHostDiscovered(" + JSONObject.quote(discovered) + ");",
                                        null
                                    ));
                                }
                            }
                        });
                    }
                }
                @Override public void onServiceLost(NsdServiceInfo service) {}
                @Override public void onDiscoveryStopped(String serviceType) {}
                @Override public void onStartDiscoveryFailed(String serviceType, int errorCode) {}
                @Override public void onStopDiscoveryFailed(String serviceType, int errorCode) {}
            };
            nsdManager.discoverServices("_gemigravity._tcp.", NsdManager.PROTOCOL_DNS_SD, discoveryListener);
        } catch (Exception ignored) {}
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        try {
            if (nsdManager != null && discoveryListener != null) {
                nsdManager.stopServiceDiscovery(discoveryListener);
            }
        } catch (Exception ignored) {}
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, @Nullable Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_VOICE && resultCode == RESULT_OK && data != null) {
            ArrayList<String> results = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
            if (results != null && !results.isEmpty()) {
                String text = results.get(0);
                webView.evaluateJavascript(
                    "window.GemiMobile && window.GemiMobile.onVoiceResult(" + JSONObject.quote(text) + ");",
                    null
                );
            }
        }
    }

    private class PetBridge {
        @JavascriptInterface
        public String getConfig() {
            SharedPreferences prefs = getSharedPreferences(PREFS, MODE_PRIVATE);
            try {
                JSONObject obj = new JSONObject();
                obj.put("baseUrl", prefs.getString(KEY_URL, ""));
                obj.put("token", prefs.getString(KEY_TOKEN, ""));
                return obj.toString();
            } catch (Exception e) {
                return "{}";
            }
        }

        @JavascriptInterface
        public void saveConfig(String baseUrl, String token) {
            SharedPreferences prefs = getSharedPreferences(PREFS, MODE_PRIVATE);
            prefs.edit()
                .putString(KEY_URL, baseUrl == null ? "" : baseUrl.trim())
                .putString(KEY_TOKEN, token == null ? "" : token.trim())
                .apply();
            runOnUiThread(() -> maybeStartMonitorService());
        }

        @JavascriptInterface
        public String getAppVersion() {
            try {
                return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
            } catch (Exception e) {
                return "1.2";
            }
        }

        @JavascriptInterface
        public void openExternalUrl(String url) {
            if (url == null || url.trim().isEmpty()) return;
            runOnUiThread(() -> {
                try {
                    Intent intent = new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url.trim()));
                    startActivity(intent);
                } catch (Exception ignored) {}
            });
        }

        @JavascriptInterface
        public void startVoice() {
            runOnUiThread(() -> {
                Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
                intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en-US");
                intent.putExtra(RecognizerIntent.EXTRA_PROMPT, "Speak your command for GemiGravity...");
                try {
                    startActivityForResult(intent, REQ_VOICE);
                } catch (Exception ignored) {}
            });
        }
    }
}
