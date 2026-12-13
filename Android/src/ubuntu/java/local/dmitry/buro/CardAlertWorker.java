package local.dmitry.buro;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.SystemClock;
import androidx.core.app.NotificationCompat;
import androidx.work.Data;
import androidx.work.ExistingWorkPolicy;
import androidx.work.OneTimeWorkRequest;
import androidx.work.Operation;
import androidx.work.WorkManager;
import androidx.work.Worker;
import androidx.work.WorkerParameters;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.json.JSONException;
import org.json.JSONObject;

/** Read-only background checks through the existing private, pinned phone transport. */
public final class CardAlertWorker extends Worker {
    static final String OPEN="app.aicommandcenter.ubuntu.OPEN_ALERT";
    private static final String CHANNEL="card-updates";
    private static final String TAG="ubuntu-alerts";
    private static final String SESSION="subscription";
    private static final String EVENTS="events";
    private static final String ID="card";
    private static final String LAST="lastAttempt";
    private static final String UPGRADE="upgrade";

    public CardAlertWorker(Context context, WorkerParameters params) {super(context,params);}

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(TAG,Context.MODE_PRIVATE);
    }
    private static boolean allowed(Context c) {
        if (Build.VERSION.SDK_INT>=33 && c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)
            return false;
        NotificationManager m=c.getSystemService(NotificationManager.class);
        if (!m.areNotificationsEnabled()) return false;
        if (Build.VERSION.SDK_INT>=26) {
            NotificationChannel ch=m.getNotificationChannel(CHANNEL);
            if (ch!=null && ch.getImportance()==NotificationManager.IMPORTANCE_NONE) return false;
        }
        return true;
    }

    static synchronized JSONObject settings(Context c, Boolean requested) throws JSONException {
        SharedPreferences p=prefs(c);
        boolean possible=UbuntuPhone.connection(c).contains("connection") && allowed(c);
        if (p.contains(SESSION) && (!possible || Boolean.FALSE.equals(requested))) disable(c);
        if (Boolean.TRUE.equals(requested) && possible && !p.contains(SESSION)) {
            if (Build.VERSION.SDK_INT>=26) c.getSystemService(NotificationManager.class)
                .createNotificationChannel(new NotificationChannel(CHANNEL,"Задачи Ubuntu",NotificationManager.IMPORTANCE_DEFAULT));
            String session=UUID.randomUUID().toString();
            p.edit().putString(SESSION,session).remove(UPGRADE).apply();
            schedule(c,session,0,AlertSnapshot.remaining(p.getLong(LAST,-1),SystemClock.elapsedRealtime()));
        }
        return new JSONObject().put("enabled",p.contains(SESSION))
            .put("upgrade",p.getBoolean(UPGRADE,false)).put("ready",p.contains(EVENTS));
    }

    static synchronized void disable(Context c) {
        prefs(c).edit().remove(SESSION).remove(EVENTS).remove(UPGRADE).apply();
        WorkManager.getInstance(c).cancelAllWorkByTag(TAG);
        c.getSystemService(NotificationManager.class).cancelAll();
    }

    static synchronized String consume(Context c, Intent intent) throws JSONException {
        SharedPreferences p=prefs(c);
        String session=p.getString(SESSION,null), card=intent.getStringExtra(ID);
        if (session==null || !session.equals(intent.getStringExtra(SESSION)) || card==null) return null;
        return new JSONObject(p.getString(EVENTS,"{}")).has(card) ? card : null;
    }

    // WorkManager periodic requests require 15 minutes. Schedule just the next
    // delayed read. Alternating unique names avoid growing a dependency chain
    // and make scheduling idempotent if a worker resumes after process death.
    private static Operation schedule(Context context,String session,int slot,long delay) {
        OneTimeWorkRequest request=new OneTimeWorkRequest.Builder(CardAlertWorker.class)
            .addTag(TAG).setInitialDelay(delay,TimeUnit.MILLISECONDS)
            .setInputData(new Data.Builder().putString(SESSION,session).putInt("slot",slot).build()).build();
        return WorkManager.getInstance(context).enqueueUniqueWork(TAG+"-"+session+"-"+slot,ExistingWorkPolicy.KEEP,request);
    }

    private boolean active(String session) {
        return !isStopped() && session!=null && session.equals(prefs(getApplicationContext()).getString(SESSION,null));
    }

    @Override public Result doWork() {
        Context c=getApplicationContext();
        SharedPreferences p=prefs(c);
        String session=getInputData().getString(SESSION);
        boolean due;
        Map<String,?> encrypted;
        synchronized (CardAlertWorker.class) {
            if (!active(session)) return Result.success();
            if (!allowed(c) || !UbuntuPhone.connection(c).contains("connection")) {
                disable(c);return Result.success();
            }
            // Capture this pairing before releasing the lock. An old worker
            // may never pick up credentials from a later pairing.
            encrypted=UbuntuPhone.connection(c).getAll();
            long now=SystemClock.elapsedRealtime();
            due=AlertSnapshot.remaining(p.getLong(LAST,-1),now)==0;
            // Throttle even failed connections and system retries.
            if (due && !p.edit().putLong(LAST,now).commit()) return Result.retry();
        }
        if (due) try {
            JSONObject response=UbuntuPhone.alerts(encrypted);
            synchronized (CardAlertWorker.class) {
                if (!active(session)) return Result.success();
                int status=response.getInt("status");
                if (status==401 || status==409) {
                    disable(c);
                    if (status==409) p.edit().putBoolean(UPGRADE,true).apply();
                    return Result.success();
                }
                if (status==200 && allowed(c)) {
                    JSONObject current=response.getJSONObject("data").getJSONObject("alerts");
                    JSONObject prior=p.contains(EVENTS) ? new JSONObject(p.getString(EVENTS,"{}")) : null;
                    var changed=AlertSnapshot.changes(prior,current);
                    if (!p.edit().putString(EVENTS,current.toString()).commit()) return Result.retry();
                    for (var event:changed.entrySet()) post(c,session,event.getKey(),event.getValue());
                }
            }
        } catch (Exception offline) {
            // No retries inside this poll. Keep the previous cursor; never log secrets.
        }
        Operation next;
        synchronized (CardAlertWorker.class) {
            if (!active(session)) return Result.success();
            long wait=due ? AlertSnapshot.INTERVAL : AlertSnapshot.remaining(p.getLong(LAST,-1),SystemClock.elapsedRealtime());
            next=schedule(c,session,1-getInputData().getInt("slot",0),wait);
        }
        try {
            next.getResult().get(15,TimeUnit.SECONDS);
            return Result.success();
        } catch (Exception unavailable) {return Result.retry();}
    }

    private void post(Context c,String session,String card,String event) {
        NotificationManager manager=c.getSystemService(NotificationManager.class);
        if (event==null) {manager.cancel(card,1);return;}
        if (Build.VERSION.SDK_INT>=33 && c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED) return;
        Intent intent=new Intent(c,MainActivity.class).setAction(OPEN)
            .setData(new Uri.Builder().scheme("acc").authority("card").appendPath(card).build())
            .putExtra(ID,card).putExtra(SESSION,session)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent open=PendingIntent.getActivity(c,0,intent,PendingIntent.FLAG_IMMUTABLE|PendingIntent.FLAG_UPDATE_CURRENT);
        Notification notification=new NotificationCompat.Builder(c,CHANNEL)
            .setSmallIcon(R.drawable.card_alert).setVisibility(NotificationCompat.VISIBILITY_SECRET)
            .setContentTitle(AlertSnapshot.label(event)).setContentText("Открыть карточку в Центре задач ИИ")
            .setContentIntent(open).setAutoCancel(true).build();
        manager.notify(card,1,notification);
    }
}
