# SPDX-License-Identifier: GPL-3.0-or-later
"""Processo figlio che esegue UN broadcaster dell'addon e termina.

Uso (lo avvia `resolver.py`, mai a mano):
    python -I worker.py <cartella_addon> <cartella_shim>
Richiesta JSON su stdin, risposta JSON (una riga) su stdout. Qualsiasi `print`
dell'addon finisce su stderr, così non rovina la risposta. Un errore o un blocco
del broadcaster resta confinato qui: il processo principale lo uccide allo scadere.

Questo file non importa nulla del pacchetto `wltv_resolver`: gira con `-I`.
Su Android non c'è un Python da avviare: lì si usa `run_inside`, nello stesso processo.
"""

import importlib
import importlib.util
import json
import os
import sys
import threading
import traceback

# Campi di `BroadcasterResult` che servono a Palinsestra.
FIELDS = (
    "Url",
    "Title",
    "Plot",
    "VerifyPeer",
    "UserAgent",
    "Subtitles",
    "UseInputStreamAdaptive",
    "LicenseKey",
    "LicenseType",
    "ManifestType",
    "ManifestUpdateParameter",
    "StreamHeaders",
    "ManifestHeaders",
    "StreamSelectionType",
    "Delay",
    "DRMLegacy",
)


def _plain(value):
    """Converte in tipi JSON (gli oggetti dell'addon diventano dizionari)."""
    if value is None or isinstance(value, (bool, int, float, str)):
        return value
    if isinstance(value, dict):
        return {str(k): _plain(v) for k, v in value.items()}
    if isinstance(value, (list, tuple, set)):
        return [_plain(v) for v in value]
    if hasattr(value, "__dict__"):
        return {k: _plain(v) for k, v in vars(value).items() if not k.startswith("_")}
    return str(value)


def _serialize(res):
    if res is None:
        return None
    if isinstance(res, str):
        return {"Url": res}
    out = {}
    for name in FIELDS:
        value = getattr(res, name, None)
        if value is not None and value != "":
            out[name] = _plain(value)
    items = getattr(res, "PlayableMediaItems", None)
    if items:
        out["PlayableMediaItems"] = _plain(items)
    # `UserAgent = True` significa "usa quello predefinito dell'addon".
    if out.get("UserAgent") is True:
        try:
            from lib import const

            out["UserAgent"] = const.USER_AGENT
        except Exception:
            out.pop("UserAgent")
    return out


def _resolved_from_player():
    """Se il broadcaster ha chiamato direttamente `setResolvedUrl`, usa quel ListItem."""
    import xbmcplugin

    for ok, item in reversed(xbmcplugin.resolved):
        path = item.getPath() if ok and item is not None else ""
        if path:
            return {"Url": path, "Properties": dict(getattr(item, "properties", {}))}
    return None


def _tvchannels(channel, args, headers):
    """Canale servito dall'API di WorldLiveTV: l'URL finale è il redirect della richiesta."""
    import requests
    from lib import utils

    list_name, group_id, channel_id = args
    url = (
        f"{utils.API_DOMAIN}/{list_name}/live?{utils.getApikeyParameter()}"
        f"channel={channel_id}&group={group_id}"
    )
    resp = requests.get(url, allow_redirects=False, timeout=15)
    if 300 <= resp.status_code < 304 and resp.headers.get("Location"):
        location = resp.headers["Location"]
        if location.startswith("plugin://"):
            return {"RedirectPlugin": location}
        url = location
    return {"Url": url, "UseInputStreamAdaptive": False}


def _lists():
    """Liste e gruppi che WorldLiveTV offre oggi: gli stessi di «Personalizza Liste» dell'addon.

    L'indirizzo del servizio e il filtro stanno nell'addon, non in Palinsestra.
    """
    from lib import utils

    out = []
    for item in utils.apiRequester("/all/groups.json"):
        if not isinstance(item, dict) or not item.get("Enabled"):
            continue
        if utils.TAG_ADDON_KODILIST not in (item.get("Tags") or []):
            continue
        name = str(item.get("Name") or "")
        if not name:
            continue
        groups = []
        for group in item.get("Groups") or []:
            if isinstance(group, dict) and group.get("Id"):
                label = group.get("Description") or group.get("Name") or group["Id"]
                groups.append({"id": str(group["Id"]), "name": str(label)})
        out.append({"id": name, "name": str(item.get("DisplayName") or name), "groups": groups})
    return {"lists": out}


def _list_url(picks):
    """Indirizzo della lista composta: lo calcola l'addon, come per la sua lista personale.

    `picks`: `{id della lista: [id dei gruppi]}`; nessun gruppo o `*` = tutta la lista.
    """
    from lib import utils
    from lib.customlist import CustomList, ListType
    from lib.m3u.m3ulist import M3UList

    chosen = []
    for list_id, groups in picks.items():
        groups = [str(g) for g in groups or []]
        if not groups or "*" in groups:
            groups = ["*"]
        chosen.append(M3UList(Id=str(list_id), Name=str(list_id), Groups=groups))
    if not chosen:
        raise LookupError("nessuna lista scelta")
    whole = len(chosen) == 1 and chosen[0].Groups == ["*"]
    kind = ListType.Official if whole else ListType.Personal
    return {"url": utils.computeListUrl(CustomList("palinsestra", "Palinsestra", kind, chosen))}


def run(request):
    kind = request["kind"]
    if kind == "lists":
        return _lists()
    if kind == "listurl":
        return _list_url(request.get("picks") or {})
    broadcaster = request["broadcaster"]
    channel = request.get("channel", "")
    args = request.get("args", [])
    if kind == "tvchannels":
        return _tvchannels(channel, args, request.get("headers", ""))
    module_name = f"broadcaster.{broadcaster}"
    if importlib.util.find_spec(module_name) is None:
        raise LookupError(f"broadcaster '{broadcaster}' non presente nell'addon")
    module = importlib.import_module(module_name)
    if kind == "youtube":
        res = module.play(args[0], args[1], channel)
    else:
        res = module.play(channel)
    return _serialize(res) or _resolved_from_player()


_INSIDE = threading.Lock()


def run_inside(addon_dir, shim_dir, request, env):
    """Come `main`, ma dentro il processo che chiama: per Android, dove un secondo Python
    da avviare non c'è. Una richiesta alla volta; alla fine i moduli dell'addon e
    dell'imitazione di Kodi vengono dimenticati, così ogni richiesta parte pulita come
    in un processo nuovo e un addon aggiornato viene ricaricato.
    """
    addon_dir, shim_dir = str(addon_dir), str(shim_dir)
    with _INSIDE:
        saved = (dict(os.environ), list(sys.argv), os.getcwd())
        os.environ.clear()
        os.environ.update(env)
        os.environ["PALINSESTRA_WLTV_ADDON"] = addon_dir
        sys.path[:0] = [shim_dir, addon_dir]
        sys.argv = ["plugin://plugin.video.wltvhelper/", "0", ""]
        messages = []
        try:
            os.chdir(addon_dir)
            import _kodi

            messages = _kodi.messages
            return {"ok": True, "result": run(request), "messages": list(messages)}
        except Exception as exc:  # l'errore del broadcaster va restituito, non propagato
            traceback.print_exc(file=sys.stderr)
            return {
                "ok": False,
                "error": type(exc).__name__,
                "message": str(exc)[:500],
                "messages": list(messages),
            }
        finally:
            for path in (shim_dir, addon_dir):
                if path in sys.path:
                    sys.path.remove(path)
            roots = (shim_dir + os.sep, addon_dir + os.sep)
            for name, module in list(sys.modules.items()):
                if str(getattr(module, "__file__", None) or "").startswith(roots):
                    del sys.modules[name]
            importlib.invalidate_caches()
            os.environ.clear()
            os.environ.update(saved[0])
            sys.argv = saved[1]
            os.chdir(saved[2])


def main(argv):
    addon_dir, shim_dir = argv[1], argv[2]
    # stdout reale riservato alla risposta; tutto il resto va su stderr.
    out = os.fdopen(os.dup(1), "w", encoding="utf-8")
    os.dup2(2, 1)
    sys.stdout = sys.stderr
    os.environ["PALINSESTRA_WLTV_ADDON"] = addon_dir
    sys.path[:0] = [shim_dir, addon_dir]
    # In fondo: serve solo se `requests` è installato per il solo utente.
    if extra := os.environ.get("PALINSESTRA_WLTV_REQUESTS"):
        sys.path.append(extra)
    sys.argv = ["plugin://plugin.video.wltvhelper/", "0", ""]
    os.chdir(addon_dir)
    import _kodi

    try:
        request = json.loads(sys.stdin.read())
        result = run(request)
        reply = {"ok": True, "result": result, "messages": _kodi.messages}
    except Exception as exc:  # l'errore del broadcaster va restituito, non propagato
        traceback.print_exc(file=sys.stderr)
        reply = {
            "ok": False,
            "error": type(exc).__name__,
            "message": str(exc)[:500],
            "messages": _kodi.messages,
        }
    out.write(json.dumps(reply, default=str) + "\n")
    out.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
