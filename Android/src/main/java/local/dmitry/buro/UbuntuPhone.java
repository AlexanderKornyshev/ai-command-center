package local.dmitry.buro;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.net.Proxy;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import org.json.JSONArray;
import org.json.JSONObject;
import static java.nio.charset.StandardCharsets.UTF_8;

/** Only bundled UI code gets a message port. Credentials never cross it. */
final class UbuntuPhone {
    interface Reply { void post(String id, JSONObject value); }
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final SharedPreferences prefs;
    private final Reply reply;
    private final Runnable resetAlerts;
    private static final String KEY = "acc-ubuntu-v1";
    private static final String NO_LINK = "Связь с Ubuntu прервана. Проверьте сеть и состояние карточки.";
    private JSONObject saved;
    private OkHttpClient client;
    private int selected;

    static SharedPreferences connection(Context context) {
        return context.getSharedPreferences(KEY,Context.MODE_PRIVATE);
    }
    UbuntuPhone(Context context, Reply reply, Runnable resetAlerts) {
        this.resetAlerts=resetAlerts;
        this.reply=reply;
        prefs=connection(context);
    }
    void close() { worker.shutdownNow(); }

    private static SecretKey key() throws Exception {
        KeyStore keys=KeyStore.getInstance("AndroidKeyStore");
        keys.load(null);
        if (keys.containsAlias(KEY)) return (SecretKey)keys.getKey(KEY,null);
        KeyGenerator kg=KeyGenerator.getInstance("AES","AndroidKeyStore");
        kg.init(new KeyGenParameterSpec.Builder(KEY,KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return kg.generateKey();
    }
    private void save(JSONObject data) throws Exception {
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE,key());
        String encrypted=Base64.encodeToString(cipher.doFinal(data.toString().getBytes(UTF_8)),Base64.NO_WRAP);
        if (!prefs.edit().putString("iv",Base64.encodeToString(cipher.getIV(),Base64.NO_WRAP))
                .putString("connection",encrypted).commit()) throw new java.io.IOException();
    }
    private static JSONObject decrypt(Map<String,?> encoded) throws Exception {
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,Base64.decode((String)encoded.get("iv"),Base64.NO_WRAP)));
        return new JSONObject(new String(cipher.doFinal(Base64.decode((String)encoded.get("connection"),Base64.NO_WRAP)),UTF_8));
    }
    static JSONObject alerts(Map<String,?> encrypted) throws Exception {
        JSONObject config=decrypt(encrypted);
        String host=config.getJSONArray("hosts").getString(config.getInt("selected"));
        return request(trusted(config.getString("pin")),host,config.getString("token"),"/alerts",null);
    }
    private void load() throws Exception {
        if (saved!=null || !prefs.contains("connection")) return;
        JSONObject config=decrypt(prefs.getAll());
        client=trusted(config.getString("pin"));
        saved=config;
        selected=config.optInt("selected",0);
    }
    private static String network(String host) {
        if (!host.matches("[0-9]{1,3}(\\.[0-9]{1,3}){3}")) throw new IllegalArgumentException();
        String[] parts=host.split("\\.");
        for (String part:parts) if (Integer.parseInt(part)>255 || !part.equals(String.valueOf(Integer.parseInt(part)))) throw new IllegalArgumentException();
        int a=Integer.parseInt(parts[0]), b=Integer.parseInt(parts[1]);
        if (a==100 && b>=64 && b<=127) return "Tailscale";
        if (a==10 || a==172 && b>=16 && b<=31 || a==192 && b==168) return "Домашний Wi-Fi";
        throw new IllegalArgumentException();
    }
    private static OkHttpClient trusted(String pin) throws Exception {
        if (!pin.matches("[0-9a-f]{64}")) throw new IllegalArgumentException();
        byte[] expected=okio.ByteString.decodeHex(pin).toByteArray();
        // Pin the exact self-signed leaf from the locally displayed QR. OkHttp
        // independently verifies the destination IP against the certificate SAN.
        X509TrustManager trust=new X509TrustManager() {
            public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
            public void checkClientTrusted(X509Certificate[] chain,String auth) throws CertificateException {
                throw new CertificateException();
            }
            public void checkServerTrusted(X509Certificate[] chain,String auth) throws CertificateException {
                if (chain==null || chain.length!=1) throw new CertificateException();
                chain[0].checkValidity();
                try {
                    byte[] digest=MessageDigest.getInstance("SHA-256").digest(chain[0].getEncoded());
                    if (!MessageDigest.isEqual(expected,digest)) throw new CertificateException();
                } catch (java.security.NoSuchAlgorithmException e) { throw new CertificateException(e); }
            }
        };
        SSLContext ssl=SSLContext.getInstance("TLS");
        ssl.init(null,new TrustManager[]{trust},null);
        return new OkHttpClient.Builder().proxy(Proxy.NO_PROXY).sslSocketFactory(ssl.getSocketFactory(),trust)
            .followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false)
            .connectTimeout(4,TimeUnit.SECONDS).callTimeout(16,TimeUnit.SECONDS).build();
    }
    private static JSONObject request(OkHttpClient http,String host,String token,String path,JSONObject body) throws Exception {
        network(host);
        Request.Builder builder=new Request.Builder().url("https://"+host+":47861/api"+path);
        if (token!=null) builder.header("Authorization","Bearer "+token);
        if (body!=null) builder.post(RequestBody.create(body.toString(),MediaType.get("application/json")));
        boolean development=path.endsWith("/development");
        if (development) http=http.newBuilder().readTimeout(62,TimeUnit.SECONDS).callTimeout(65,TimeUnit.SECONDS).build();
        var call = http.newCall(builder.build());
        try (var response=call.execute()) {
            if (response.body()==null || response.body().contentLength()>(development ? 10 : 2)*1024*1024) throw new java.io.IOException();
            return new JSONObject().put("status",response.code()).put("data",new JSONObject(response.body().string()));
        }
    }
    private JSONObject status() throws Exception {
        JSONObject out=new JSONObject().put("paired",saved!=null);
        if (saved!=null) {
            JSONArray options=new JSONArray(), hosts=saved.getJSONArray("hosts");
            for (int i=0;i<hosts.length();i++) options.put(network(hosts.getString(i)));
            out.put("options",options).put("selected",selected);
        }
        return out;
    }
    private void error(String id,String text) {
        try { reply.post(id,new JSONObject().put("error",text)); }
        catch (org.json.JSONException ignored) {}
    }
    void pair(String raw) {
        worker.execute(()->{
            try {
                JSONObject qr=new JSONObject(raw);
                JSONArray hosts=qr.getJSONArray("hosts");
                String code=qr.getString("code"),pin=qr.getString("pin");
                if (qr.getInt("acc")!=1 || hosts.length()<1 || hosts.length()>2 || !code.matches("[0-9a-f]{64}")) throw new IllegalArgumentException();
                for(int i=0;i<hosts.length();i++) network(hosts.getString(i));
                OkHttpClient http=trusted(pin);
                int index=0;
                // When both addresses are offered, pair on home Wi-Fi first.
                if (hosts.length()==2 && network(hosts.getString(1)).equals("Домашний Wi-Fi")) index=1;
                JSONObject result=request(http,hosts.getString(index),null,"/pair",new JSONObject().put("code",code));
                if (result.getInt("status")!=200) {error("pair","Код устарел. Откройте новый QR-код на Ubuntu.");return;}
                String token=result.getJSONObject("data").getString("token");
                if (!token.matches("[0-9a-f]{64}")) throw new IllegalArgumentException();
                JSONObject cfg=new JSONObject().put("token",token).put("hosts",hosts).put("pin",pin).put("selected",index);
                resetAlerts.run();
                save(cfg);
                client=http; saved=cfg; selected=index;
                reply.post("pair",status());
            } catch (Exception e) { error("pair","Не удалось подключиться. Проверьте сеть и QR-код на Ubuntu."); }
        });
    }
    void receive(JSONObject message) {
        worker.execute(()->{
            String id=message.optString("id","");
            try {
                String kind=message.getString("kind");
                if (kind.equals("forget")) {
                    resetAlerts.run();
                    prefs.edit().clear().commit(); saved=null; client=null;
                    reply.post(id,status()); return;
                }
                load();
                if (kind.equals("status")) { reply.post(id,status()); return; }
                if (saved==null) {error(id,"Подключите телефон заново.");return;}
                JSONArray hosts=saved.getJSONArray("hosts");
                if (kind.equals("switch")) {
                    int next=message.getInt("selected");
                    network(hosts.getString(next));
                    save(saved.put("selected",next)); selected=next;
                    reply.post(id,status()); return;
                }
                String path=message.getString("path");
                boolean post=message.getString("method").equals("POST");
                if (!kind.equals("api") || !path.matches(post ? "/cards(/card-[A-Za-z0-9_-]+/(preview|start|plan|development))?" : "/(board|cards/card-[A-Za-z0-9_-]+)"))
                    throw new IllegalArgumentException();
                reply.post(id,request(client,hosts.getString(selected),saved.getString("token"),path,post ? message.getJSONObject("body") : null));
            } catch (Exception e) { error(id,NO_LINK); }
        });
    }
}
