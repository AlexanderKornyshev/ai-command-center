"""Desktop notifications for card events that need the owner: a result to review or a confirmation."""
from gi.repository import Gio, GLib

ACTION="open-card"


def stopped(status):
    return any(w in (status or "") for w in ("Ошибка","Остановлено","Прервано","Отменено","не принят","Отклонено","Нет подтверждения","Нет подтверждённой"))


def message(prev, now, title):
    """prev and now are (stage, status). Returns (headline, body) or None. Pure, for tests."""
    if not prev or prev==now:
        return None
    stage,status=now
    name=(title or "Без названия")[:80]
    if "Нужно подтверждение" in (status or "") and "Нужно подтверждение" not in (prev[1] or ""):
        return "Нужно ваше подтверждение",name+" · "+status
    if stage=="review" and prev[0]!="review":
        failed=stopped(status)
        return ("Задача остановилась" if failed else "Готово к проверке"),name+" · "+(status or "")
    return None


def install(app, open_card):
    """Register app.open-card so a click on a notification opens that card."""
    if app.lookup_action(ACTION):
        return
    action=Gio.SimpleAction.new(ACTION,GLib.VariantType.new("s"))
    action.connect("activate",lambda _a,value:open_card(value.get_string()))
    app.add_action(action)


def send(window, key, prev, now, title):
    found=message(prev,now,title)
    if not found or window.is_active():
        return False
    app=window.get_application()
    if app is None:
        return False
    headline,body=found
    n=Gio.Notification.new(headline)
    n.set_body(body[:240])
    n.set_default_action_and_target_value("app."+ACTION,GLib.Variant.new_string(key))
    app.send_notification("acc-"+key,n)
    return True
