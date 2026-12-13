package local.dmitry.buro;

import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.util.Base64;
import android.webkit.WebMessage;
import android.webkit.WebMessagePort;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.activity.ComponentActivity;
import com.journeyapps.barcodescanner.ScanContract;
import com.journeyapps.barcodescanner.ScanOptions;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.util.Collections;
import java.util.concurrent.TimeUnit;
import okhttp3.Call;
import okhttp3.Callback;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;
import okhttp3.WebSocket;
import okhttp3.WebSocketListener;
import okio.ByteString;
import org.json.JSONException;
import org.json.JSONObject;

public final class MainActivity extends ComponentActivity {
    private static final String ORIGIN = "https://appassets.androidplatform.net";
    private static final int MAX_FRAME = 2 * 1024 * 1024;
    private final OkHttpClient network = new OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .callTimeout(15, TimeUnit.SECONDS)
        .pingInterval(20, TimeUnit.SECONDS)
        .build();
    // Only the Ubuntu flavor includes the notification worker and permission.
    interface AlertFactory { Alerts create(MainActivity activity); }
    interface Alerts {
        void configure(JSONObject message) throws JSONException;
        void reset();
    }
    private Alerts alerts;
    private UbuntuPhone ubuntu;
    private WebView page;
    private WebMessagePort bridge;
    private WebSocket socket;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        if ("ubuntu".equals(BuildConfig.FLAVOR)) {
            alerts = ((AlertFactory)getApplication()).create(this);
            ubuntu = new UbuntuPhone(this, this::phoneReply, alerts::reset);
        }
        var scanner = registerForActivityResult(new ScanContract(), result -> {
            if (result.getContents() != null) {
                if (ubuntu != null) ubuntu.pair(result.getContents());
                else emit("scan", "", "value", result.getContents());
            }
        });
        page = new WebView(this);
        if (ubuntu != null) {
            getOnBackPressedDispatcher().addCallback(this,new androidx.activity.OnBackPressedCallback(true) {
                @Override public void handleOnBackPressed() {
                    page.evaluateJavascript("window.phoneBack ? window.phoneBack() : false",
                        handled -> { if (!"true".equals(handled)) moveTaskToBack(true); });
                }
            });
        }
        page.setBackgroundColor(0xff09111a);
        page.getSettings().setJavaScriptEnabled(true);
        page.getSettings().setDomStorageEnabled(true);
        page.getSettings().setAllowFileAccess(false);
        page.getSettings().setAllowContentAccess(false);
        page.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri url = request.getUrl();
                if ("https".equals(url.getScheme()) && "appassets.androidplatform.net".equals(url.getHost())
                        && "GET".equals(request.getMethod())) {
                    String path = url.getPath();
                    if (ubuntu != null && "/relay.js".equals(path)) path = "/ubuntu.js";
                    return asset(path);
                }
                return missing();
            }

            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri url = request.getUrl();
                if (request.hasGesture() && request.isForMainFrame() && "https".equals(url.getScheme())) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, url)); }
                    catch (android.content.ActivityNotFoundException ignored) {}
                }
                return true;
            }

            @Override public void onPageFinished(WebView view, String url) {
                if (bridge != null || !url.equals(ORIGIN + "/")) return;
                WebMessagePort[] ports = page.createWebMessageChannel();
                bridge = ports[0];
                bridge.setWebMessageCallback(new WebMessagePort.WebMessageCallback() {
                    @Override public void onMessage(WebMessagePort port, WebMessage message) {
                        try {
                            JSONObject json = new JSONObject(message.getData());
                            if ("scan".equals(json.getString("kind"))) {
                                ScanOptions options = new ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                                    .setBeepEnabled(false);
                                if (ubuntu != null) {
                                    options.setOrientationLocked(false);
                                } else {
                                    options.setPrompt("Point the camera at the QR code on your Mac");
                                }
                                scanner.launch(options);
                            } else {
                                if (alerts != null && "notifications".equals(json.getString("kind"))) alerts.configure(json);
                                else if (ubuntu != null) ubuntu.receive(json);
                                else receive(json);
                            }
                        } catch (JSONException | IllegalArgumentException ignored) {}
                    }
                });
                page.postWebMessage(new WebMessage("buro-android", new WebMessagePort[]{ports[1]}), Uri.parse(ORIGIN));
            }
        });
        setContentView(page);
        page.loadUrl(ORIGIN + "/");
    }

    void phoneReply(String id, JSONObject result) {
        emit("ubuntu", id, "value", result);
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (alerts != null) {
            setIntent(intent);
            // The UI also consumes the intent on the first successful handshake.
            phoneReply("notification", new JSONObject());
        }
    }

    private WebResourceResponse asset(String path) {
        if ("/".equals(path)) path = "/index.html";
        if (path == null || !path.matches("/(?:[a-z0-9-]+\\.(?:js|css|png|html|webmanifest)|portrait/[a-z]+\\.jpg)")) {
            return missing();
        }
        String type = path.endsWith(".js") ? "text/javascript" : path.endsWith(".css") ? "text/css"
            : path.endsWith(".png") ? "image/png" : path.endsWith(".jpg") ? "image/jpeg"
            : path.endsWith(".html") ? "text/html" : "application/manifest+json";
        try {
            var response = new WebResourceResponse(type, type.startsWith("image/") ? null : "UTF-8",
                getAssets().open(path.substring(1)));
            response.setResponseHeaders(Collections.singletonMap("Content-Security-Policy",
                "default-src 'none'; script-src 'self'; img-src 'self'; style-src 'self' 'unsafe-inline'; manifest-src 'self'; base-uri 'none'"));
            return response;
        } catch (IOException ignored) {
            return missing();
        }
    }

    private WebResourceResponse missing() {
        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not found",
            Collections.emptyMap(), new ByteArrayInputStream(new byte[0]));
    }

    private void receive(JSONObject message) throws JSONException {
        String id = message.optString("id");
        switch (message.getString("kind")) {
            case "register": {
                var payload = new JSONObject().put("code", message.getString("code"))
                    .put("name", message.getString("name"));
                var request = new Request.Builder().url(relay(message) + "/v1/devices/register")
                    .post(RequestBody.create(payload.toString(), MediaType.get("application/json")));
                http(id, request.build());
                break;
            }
            case "status":
                http(id, authenticated(relay(message), "/v1/device", message.getString("token")).build());
                break;
            case "connect":
                connect(id, authenticated(relay(message), "/v1/connect", message.getString("token")).build());
                break;
            case "send": {
                byte[] data = Base64.decode(message.getString("data"), Base64.NO_WRAP);
                if (socket == null || data.length > MAX_FRAME || !socket.send(ByteString.of(data))) {
                    emit("closed", id, "", null);
                }
                break;
            }
            case "close":
                if (socket != null) socket.cancel();
                socket = null;
                break;
            default: break;
        }
    }

    private static String relay(JSONObject message) throws JSONException {
        java.net.URI uri = java.net.URI.create(message.getString("relay"));
        if (!"https".equals(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null ||
            uri.getQuery() != null || uri.getFragment() != null || !uri.getPath().isEmpty()) {
            throw new IllegalArgumentException("Invalid relay origin");
        }
        return uri.toASCIIString();
    }

    private Request.Builder authenticated(String relay, String path, String token) {
        if (!token.matches("[A-Za-z0-9_-]{43}")) throw new IllegalArgumentException();
        return new Request.Builder().url(relay + path).header("Authorization", "Bearer " + token);
    }

    private void http(String id, Request request) {
        network.newCall(request).enqueue(new Callback() {
            @Override public void onFailure(Call call, IOException failure) {
                emit("http", id, "status", 0);
            }

            @Override public void onResponse(Call call, Response response) {
                try (response) {
                    String body = response.body().source().readUtf8(Math.min(
                        response.peekBody(4096).contentLength(), 4096));
                    emit("http", id, "status", response.code(), "body", new JSONObject(body));
                } catch (IOException | JSONException ignored) {
                    emit("http", id, "status", response.code());
                }
            }
        });
    }

    private void connect(String id, Request request) {
        if (socket != null) socket.cancel();
        socket = network.newWebSocket(request, new WebSocketListener() {
            @Override public void onMessage(WebSocket channel, String text) {
                if (text.length() <= 1024) emit("event", id, "data", text);
            }

            @Override public void onMessage(WebSocket channel, ByteString bytes) {
                if (bytes.size() <= MAX_FRAME) {
                    emit("frame", id, "data", Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP));
                }
            }

            @Override public void onClosed(WebSocket channel, int code, String reason) {
                emit("closed", id, "status", 0);
            }

            @Override public void onFailure(WebSocket channel, Throwable failure, Response response) {
                emit("closed", id, "status", response == null ? 0 : response.code());
            }
        });
    }

    private void emit(String kind, String id, String key, Object value) {
        emit(kind, id, key, value, "", null);
    }

    private void emit(String kind, String id, String first, Object value, String second, Object extra) {
        runOnUiThread(() -> {
            if (bridge == null) return;
            try {
                JSONObject message = new JSONObject().put("kind", kind).put("id", id);
                if (!first.isEmpty()) message.put(first, value);
                if (!second.isEmpty()) message.put(second, extra);
                bridge.postMessage(new WebMessage(message.toString()));
            } catch (JSONException | IllegalStateException ignored) {}
        });
    }

    @Override protected void onDestroy() {
        if (socket != null) socket.cancel();
        if (ubuntu != null) ubuntu.close();
        network.dispatcher().cancelAll();
        if (bridge != null) bridge.close();
        bridge = null;
        page.destroy();
        super.onDestroy();
    }
}
