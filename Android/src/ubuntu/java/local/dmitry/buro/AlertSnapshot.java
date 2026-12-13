package local.dmitry.buro;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.json.JSONException;
import org.json.JSONObject;

/** No titles or message contents are kept in the notification cursor. */
final class AlertSnapshot {
    static final long INTERVAL=TimeUnit.MINUTES.toMillis(3);

    static long remaining(long last, long now) {
        if (last<0 || now<last) return 0; // No previous attempt, or the phone rebooted.
        return Math.max(0,INTERVAL-(now-last));
    }

    static String label(String event) {
        if (event.startsWith("confirm-")) return "Нужно подтверждение OpenCode";
        if (event.startsWith("stopped-")) return "Задача остановилась";
        return "Готово к проверке";
    }

    static Map<String,String> changes(JSONObject previous, JSONObject current) throws JSONException {
        Map<String,String> changed=new LinkedHashMap<>();
        for (var keys=current.keys();keys.hasNext();) {
            String card=keys.next();
            String event=current.getString(card);
            if (!card.matches("card-[A-Za-z0-9_-]+") || !event.matches("(confirm|review|stopped)-[0-9a-f]{32}"))
                throw new JSONException("Invalid event");
            if (previous!=null && !event.equals(previous.optString(card))) changed.put(card,event);
        }
        // The first successful poll is silent. Missing cards clear outdated alerts.
        if (previous!=null) for (var keys=previous.keys();keys.hasNext();) {
            String card=keys.next();
            if (!current.has(card)) changed.put(card,null);
        }
        return changed;
    }
}
