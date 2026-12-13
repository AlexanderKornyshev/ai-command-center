package local.dmitry.buro;

import android.Manifest;
import android.app.Application;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import org.json.JSONException;
import org.json.JSONObject;

/** The notification switch and permission flow belong only to the paired Ubuntu client. */
public final class UbuntuApplication extends Application implements MainActivity.AlertFactory {
    @Override public MainActivity.Alerts create(MainActivity activity) {
        return new Settings(activity);
    }

    private static final class Settings implements MainActivity.Alerts {
        private final MainActivity activity;
        private final ActivityResultLauncher<String> permission;
        private String waiting;

        Settings(MainActivity activity) {
            this.activity=activity;
            permission=activity.registerForActivityResult(new ActivityResultContracts.RequestPermission(), allowed -> {
                String id=waiting;
                waiting=null;
                if (id!=null) answer(id,allowed);
            });
        }

        @Override public void configure(JSONObject message) throws JSONException {
            String id=message.getString("id");
            if (!message.has("enabled")) {answer(id,null);return;}
            if (!(message.get("enabled") instanceof Boolean) || waiting!=null) return;
            boolean requested=message.getBoolean("enabled");
            if (requested && Build.VERSION.SDK_INT>=33 &&
                    activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) {
                waiting=id;
                permission.launch(Manifest.permission.POST_NOTIFICATIONS);
            } else answer(id,requested);
        }

        private void answer(String id, Boolean requested) {
            try {
                JSONObject info=CardAlertWorker.settings(activity,requested);
                Intent intent=activity.getIntent();
                if (intent!=null && CardAlertWorker.OPEN.equals(intent.getAction())) {
                    // Consume once, including on cold start. A public launcher intent must
                    // carry the current per-opt-in nonce and match an observed event.
                    activity.setIntent(null);
                    String card=CardAlertWorker.consume(activity,intent);
                    if (card!=null) info.put("card",card);
                }
                activity.phoneReply(id,info);
            } catch (JSONException ignored) {}
        }

        @Override public void reset() { CardAlertWorker.disable(activity); }
    }
}
