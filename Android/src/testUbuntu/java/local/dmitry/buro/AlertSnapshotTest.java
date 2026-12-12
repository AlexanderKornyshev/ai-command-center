package local.dmitry.buro;

import org.junit.Test;
import org.json.JSONException;
import org.json.JSONObject;
import static org.junit.Assert.*;

public final class AlertSnapshotTest {
    private static final String A="review-1234567890abcdef1234567890abcdef";
    private static final String B="review-2234567890abcdef1234567890abcdef";
    private static final String STOP="stopped-3234567890abcdef1234567890abcdef";
    private static final String CONFIRM="confirm-4234567890abcdef1234567890abcdef";

    @Test public void initialAndUnchangedAreSilent() throws Exception {
        JSONObject before=new JSONObject().put("card-x",A);
        assertTrue(AlertSnapshot.changes(null,before).isEmpty());
        assertTrue(AlertSnapshot.changes(before,new JSONObject(before.toString())).isEmpty());
    }

    @Test public void differentRunsAndRemovedCardsAreDistinct() throws Exception {
        JSONObject before=new JSONObject().put("card-first",A).put("card-old",STOP);
        JSONObject after=new JSONObject().put("card-first",B).put("card-x",STOP).put("card-y",CONFIRM);
        var changes=AlertSnapshot.changes(before,after);
        assertEquals(4,changes.size());
        assertTrue(changes.containsKey("card-old"));
        assertNull(changes.get("card-old"));
        assertEquals("Готово к проверке",AlertSnapshot.label(changes.get("card-first")));
        assertEquals("Задача остановилась",AlertSnapshot.label(changes.get("card-x")));
        assertEquals("Нужно подтверждение OpenCode",AlertSnapshot.label(changes.get("card-y")));
    }

    @Test public void invalidPayloadCannotOpenAnotherRoute() {
        assertThrows(JSONException.class,()->AlertSnapshot.changes(null,new JSONObject().put("card-x/start",A)));
        assertThrows(JSONException.class,()->AlertSnapshot.changes(null,new JSONObject().put("card-x","details")));
    }

    @Test public void retriesShareOneThreeMinuteWindow() {
        assertEquals(0,AlertSnapshot.remaining(-1,500));
        assertEquals(180000,AlertSnapshot.remaining(500,500));
        assertEquals(1,AlertSnapshot.remaining(500,180499));
        assertEquals(0,AlertSnapshot.remaining(500,180500));
        assertEquals(0,AlertSnapshot.remaining(500,20));
    }
}
