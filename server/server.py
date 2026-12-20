import hashlib
import hmac
import json
import os
import re
import secrets
import subprocess
import tempfile
import threading
import time
from collections import defaultdict
from pathlib import Path
from urllib.parse import urlparse

import requests
from flask import Flask, jsonify, request, send_file
from instagrapi import Client
from PIL import Image
from werkzeug.utils import secure_filename
from werkzeug.middleware.proxy_fix import ProxyFix

app = Flask(__name__)
app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1)
app.config["MAX_CONTENT_LENGTH"] = 16 * 1024 * 1024

SESSION_PATH = Path(os.environ.get("SESSION_FILE", Path(__file__).with_name("session.json")))
VIDEO_CACHE = Path(os.environ.get("VIDEO_CACHE_DIR", tempfile.gettempdir())) / "myios7app-videos"
STATE_LOCK = threading.RLock()
VIDEO_SOURCES = {}
LOGIN_ATTEMPTS = {}
CREATORS = (
    "instagram", "natgeo", "nasa", "9gag", "discovery", "justinbieber",
    "cristiano", "nba", "natgeotravel", "therock", "marvel", "pubity",
)
FEED_POOL = defaultdict(list)
REELS_POOL = defaultdict(list)
SEEN_IDS = {"feed": defaultdict(set), "reels": defaultdict(set)}
FEED_CURSOR = {}
REELS_CURSOR = {}
FEED_TIMELINE_DONE = defaultdict(bool)
REELS_SOURCE_INDEX = defaultdict(int)
CREATOR_INDEX = {"feed": defaultdict(int), "reels": defaultdict(int)}
POOL_LOCKS = {}
POOL_LOCKS_LOCK = threading.Lock()
VIDEO_CACHE_LOCKS = {}
VIDEO_CACHE_LOCKS_LOCK = threading.Lock()
VIDEO_CACHE_IN_PROGRESS = set()
VIDEO_ID_PATTERN = re.compile(r"^[A-Za-z0-9._-]{1,160}$")
MAX_VIDEO_BYTES = 100 * 1024 * 1024
VIDEO_URL_TTL = 12 * 60 * 60


def _read_state():
    if not SESSION_PATH.exists():
        return {"users": {}, "tokens": {}, "pagination": {}, "video_secret": secrets.token_hex(32)}
    with SESSION_PATH.open("r", encoding="utf-8") as state_file:
        state = json.load(state_file)
    state.setdefault("users", {})
    state.setdefault("tokens", {})
    state.setdefault("pagination", {})
    state.setdefault("video_secret", secrets.token_hex(32))
    return state


def _write_state(state):
    SESSION_PATH.parent.mkdir(parents=True, exist_ok=True)
    temporary_path = SESSION_PATH.with_suffix(".tmp")
    with temporary_path.open("w", encoding="utf-8") as state_file:
        json.dump(state, state_file)
    try:
        os.chmod(temporary_path, 0o600)
    except OSError:
        pass
    os.replace(str(temporary_path), str(SESSION_PATH))


with STATE_LOCK:
    STATE = _read_state()
    _write_state(STATE)


def _json_error(message, status):
    return jsonify({"error": message}), status


def _login_allowed(address):
    now = time.time()
    with STATE_LOCK:
        recent = [attempt for attempt in LOGIN_ATTEMPTS.get(address, []) if now - attempt < 900]
        if len(recent) >= 10:
            LOGIN_ATTEMPTS[address] = recent
            return False
        recent.append(now)
        LOGIN_ATTEMPTS[address] = recent
        return True


def _token_digest(token):
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def _authenticated_username():
    header = request.headers.get("Authorization", "")
    if not header.startswith("Bearer "):
        return None
    token = header[7:].strip()
    if not token:
        return None
    digest = _token_digest(token)
    with STATE_LOCK:
        for saved_digest, username in STATE["tokens"].items():
            if hmac.compare_digest(saved_digest, digest):
                return username
    return None


def _client_for(username):
    with STATE_LOCK:
        user = STATE["users"].get(username)
        settings = user.get("settings") if user else None
    if not settings:
        raise RuntimeError("The saved Instagram session is unavailable. Sign in again.")
    client = Client()
    client.set_settings(settings)
    return client


def _save_client(username, client, access_token=None):
    with STATE_LOCK:
        STATE["users"][username] = {"settings": client.get_settings()}
        if access_token:
            for digest, saved_username in list(STATE["tokens"].items()):
                if saved_username == username:
                    del STATE["tokens"][digest]
            STATE["tokens"][_token_digest(access_token)] = username
        _write_state(STATE)


def _media_value(media, key, default=None):
    if isinstance(media, dict):
        return media.get(key, default)
    return getattr(media, key, default)


def _first_url(value):
    if isinstance(value, str):
        return value
    if isinstance(value, dict):
        return value.get("url") or value.get("src")
    if isinstance(value, (list, tuple)) and value:
        return _first_url(value[0])
    if value is not None:
        nested_url = getattr(value, "url", None)
        if nested_url:
            return str(nested_url)
        return str(value)
    return None


def _image_url(media):
    value = _media_value(media, "thumbnail_url") or _media_value(media, "image_url")
    if value:
        return _first_url(value)
    versions = _media_value(media, "image_versions2", {}) or {}
    candidates = versions.get("candidates", []) if isinstance(versions, dict) else []
    return _first_url(candidates)


def _video_source(media):
    value = _media_value(media, "video_url")
    if value:
        return _first_url(value)
    versions = _media_value(media, "video_versions", []) or []
    return _first_url(versions)


def _caption(media):
    caption = _media_value(media, "caption_text")
    if caption is None:
        caption = _media_value(media, "caption")
    if isinstance(caption, dict):
        caption = caption.get("text", "")
    return str(caption or "")


def _owner(media):
    user = _media_value(media, "user", {}) or {}
    profile_url = _media_value(user, "profile_pic_url", "") or ""
    return {
        "username": str(_media_value(user, "username", "") or ""),
        "profile_picture_url": str(profile_url),
    }


def _make_video_url(media_id, source_url):
    if not media_id or not source_url:
        return None
    media_id = str(media_id)
    if not VIDEO_ID_PATTERN.match(media_id):
        return None
    with STATE_LOCK:
        VIDEO_SOURCES[media_id] = source_url
        secret = STATE["video_secret"]
    expiry = int(time.time()) + VIDEO_URL_TTL
    message = "{}:{}".format(media_id, expiry).encode("utf-8")
    signature = hmac.new(secret.encode("utf-8"), message, hashlib.sha256).hexdigest()
    base = os.environ.get("PUBLIC_BASE_URL", "").rstrip("/")
    if not base:
        base = request.url_root.rstrip("/")
    return "{}/api/video/{}?expires={}&signature={}".format(base, media_id, expiry, signature)


def _normalize_media(media):
    media_id = _media_value(media, "pk") or _media_value(media, "id") or ""
    media_type = _media_value(media, "media_type", 1)
    source_url = _video_source(media) if str(media_type) == "2" or _video_source(media) else None
    result = {
        "id": str(media_id),
        "username": _owner(media)["username"],
        "profile_picture_url": _owner(media)["profile_picture_url"],
        "caption": _caption(media),
        "image_url": _image_url(media),
        "video_url": _make_video_url(media_id, source_url),
        "media_type": "video" if source_url else "photo",
        "like_count": _media_value(media, "like_count", 0) or 0,
        "has_liked": bool(_media_value(media, "has_liked", False)),
    }
    return result


def _raw_items(result):
    if result is None:
        return []
    if isinstance(result, dict):
        result = result.get("items", result.get("medias", result.get("feed_items", [])))
    if not isinstance(result, (list, tuple)):
        result = [result]
    return list(result)


def _items(result):
    return _raw_items(result)


def _feed_items(payload):
    if isinstance(payload, dict):
        entries = payload.get("feed_items") or payload.get("items") or []
    else:
        entries = _raw_items(payload)
    normalized = []
    for entry in entries:
        media = _media_value(entry, "media_or_ad") or _media_value(entry, "media") or entry
        if media:
            normalized.append(_normalize_media(media))
    return normalized


def _pool_lock(username, kind):
    key = (username, kind)
    with POOL_LOCKS_LOCK:
        if key not in POOL_LOCKS:
            POOL_LOCKS[key] = threading.Lock()
        return POOL_LOCKS[key]


def _restore_pool_state(username, kind):
    seen = SEEN_IDS[kind][username]
    if seen:
        return
    with STATE_LOCK:
        saved = STATE["pagination"].get(username, {}).get(kind, {})
        seen.update(str(media_id) for media_id in saved.get("seen_ids", []))
        if kind == "feed":
            FEED_CURSOR[username] = saved.get("next_max_id")
            FEED_TIMELINE_DONE[username] = bool(saved.get("timeline_done", False))
        else:
            REELS_CURSOR[username] = saved.get("last_media_pk")
            REELS_SOURCE_INDEX[username] = int(saved.get("source_index", 0))
        CREATOR_INDEX[kind][username] = int(saved.get("creator_index", 0))


def _save_pool_state(username, kind):
    with STATE_LOCK:
        records = STATE["pagination"].setdefault(username, {})
        record = records.setdefault(kind, {})
        record["seen_ids"] = sorted(SEEN_IDS[kind][username])
        record["creator_index"] = CREATOR_INDEX[kind][username]
        if kind == "feed":
            record["next_max_id"] = FEED_CURSOR.get(username)
            record["timeline_done"] = FEED_TIMELINE_DONE[username]
        else:
            record["last_media_pk"] = REELS_CURSOR.get(username)
            record["source_index"] = REELS_SOURCE_INDEX[username]
        _write_state(STATE)


def _unique_pool_items(username, kind, items):
    pool = FEED_POOL[username] if kind == "feed" else REELS_POOL[username]
    seen = SEEN_IDS[kind][username]
    queued = {str(item.get("id", "")) for item in pool}
    for item in items:
        media_id = str(item.get("id", ""))
        if media_id and media_id not in seen and media_id not in queued:
            pool.append(item)
            queued.add(media_id)


def _creator_medias(client, creator, kind):
    user_id = client.user_id_from_username(creator)
    if kind == "feed":
        return client.user_medias(user_id, amount=20)
    return client.user_clips(user_id, amount=20)


def _next_creator_page(client, username, kind):
    index = CREATOR_INDEX[kind][username]
    CREATOR_INDEX[kind][username] = index + 1
    creator = CREATORS[index % len(CREATORS)]
    try:
        medias = _creator_medias(client, creator, kind)
    except Exception:
        app.logger.info("Could not load %s media for @%s", kind, creator, exc_info=True)
        return []
    return [_normalize_media(media) for media in medias]


def _next_feed_page(client, username):
    if not FEED_TIMELINE_DONE[username]:
        cursor = FEED_CURSOR.get(username)
        try:
            payload = client.get_timeline_feed(max_id=cursor)
            paging = payload.get("paging_info", {}) if isinstance(payload, dict) else {}
            next_cursor = (
                paging.get("next_max_id")
                or paging.get("max_id")
                or payload.get("next_max_id")
                or payload.get("max_id")
            ) if isinstance(payload, dict) else None
            if next_cursor and str(next_cursor) != str(cursor or ""):
                FEED_CURSOR[username] = str(next_cursor)
            else:
                FEED_TIMELINE_DONE[username] = True
            items = _feed_items(payload)
            if items:
                return items
        except Exception:
            app.logger.info("Timeline feed page failed; trying creator media", exc_info=True)
            FEED_TIMELINE_DONE[username] = True
    return _next_creator_page(client, username, "feed")


def _reel_id(media):
    media_id = _media_value(media, "pk") or _media_value(media, "id")
    if media_id is None:
        return None
    return str(media_id).split("_", 1)[0]


def _next_reels_page(client, username):
    source_index = REELS_SOURCE_INDEX[username]
    methods = ("reels", "explore_reels")
    if source_index < len(methods):
        method = getattr(client, methods[source_index], None)
        if callable(method):
            cursor = REELS_CURSOR.get(username)
            try:
                kwargs = {"amount": 20}
                if cursor:
                    kwargs["last_media_pk"] = int(cursor)
                medias = method(**kwargs)
                if medias:
                    REELS_CURSOR[username] = _reel_id(medias[-1]) or cursor
                    return [_normalize_media(media) for media in medias]
            except Exception:
                app.logger.info("%s Reel page failed; trying creator media", methods[source_index], exc_info=True)
        REELS_SOURCE_INDEX[username] = source_index + 1
        REELS_CURSOR[username] = None
    return _next_creator_page(client, username, "reels")


def _take_pool_page(client, username, kind, count=10):
    with _pool_lock(username, kind):
        _restore_pool_state(username, kind)
        pool = FEED_POOL[username] if kind == "feed" else REELS_POOL[username]
        refill_attempts = 0
        while len(pool) < count and refill_attempts < len(CREATORS) + 3:
            refill_attempts += 1
            items = _next_feed_page(client, username) if kind == "feed" else _next_reels_page(client, username)
            _unique_pool_items(username, kind, items)
        result = []
        seen = SEEN_IDS[kind][username]
        while pool and len(result) < count:
            item = pool.pop(0)
            media_id = str(item.get("id", ""))
            if not media_id or media_id in seen:
                continue
            seen.add(media_id)
            result.append(item)
        _save_pool_state(username, kind)
        return result, True, (FEED_CURSOR.get(username) if kind == "feed" else REELS_CURSOR.get(username))


def _video_cache_lock(media_id):
    with VIDEO_CACHE_LOCKS_LOCK:
        if media_id not in VIDEO_CACHE_LOCKS:
            VIDEO_CACHE_LOCKS[media_id] = threading.Lock()
        return VIDEO_CACHE_LOCKS[media_id]


def _cache_video(media_id, source_url):
    if not media_id or not source_url or not _trusted_video_url(source_url):
        raise ValueError("Video source is unavailable or untrusted.")
    VIDEO_CACHE.mkdir(parents=True, exist_ok=True)
    cached_path = VIDEO_CACHE / (hashlib.sha256(media_id.encode("utf-8")).hexdigest() + ".mp4")
    with _video_cache_lock(media_id):
        if cached_path.exists():
            return cached_path
        input_path = None
        output_path = str(cached_path) + ".tmp.mp4"
        try:
            response = requests.get(source_url, stream=True, timeout=(10, 45), allow_redirects=True)
            if not _trusted_video_url(response.url):
                response.close()
                raise ValueError("Untrusted video source.")
            response.raise_for_status()
            total = 0
            with tempfile.NamedTemporaryFile(delete=False, suffix=".video") as source_file:
                input_path = source_file.name
                for chunk in response.iter_content(chunk_size=1024 * 256):
                    if not chunk:
                        continue
                    total += len(chunk)
                    if total > MAX_VIDEO_BYTES:
                        raise ValueError("Video exceeds the download size limit.")
                    source_file.write(chunk)
            response.close()
            subprocess.run(
                [
                    "ffmpeg", "-nostdin", "-y", "-i", input_path,
                    "-vf", "scale='if(gt(iw,ih),min(854,iw),min(480,iw))':'if(gt(iw,ih),min(480,ih),min(854,ih))':force_original_aspect_ratio=decrease",
                    "-r", "30",
                    "-c:v", "libx264", "-profile:v", "baseline", "-level", "3.1",
                    "-pix_fmt", "yuv420p", "-c:a", "aac", "-ac", "2",
                    "-movflags", "+faststart", output_path,
                ],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=180,
            )
            os.replace(output_path, str(cached_path))
            return cached_path
        finally:
            for path in (input_path, output_path):
                if path and os.path.exists(path):
                    os.unlink(path)


def _precache_videos(items, limit=3):
    count = 0
    for item in items:
        media_id = str(item.get("id", ""))
        with STATE_LOCK:
            source_url = VIDEO_SOURCES.get(media_id)
        if item.get("media_type") != "video" or not source_url:
            continue
        with VIDEO_CACHE_LOCKS_LOCK:
            if media_id in VIDEO_CACHE_IN_PROGRESS:
                continue
            VIDEO_CACHE_IN_PROGRESS.add(media_id)

        def precache(key=media_id, url=source_url):
            try:
                _cache_video(key, url)
            except Exception:
                app.logger.info("Video precache failed for media %s", key, exc_info=True)
            finally:
                with VIDEO_CACHE_LOCKS_LOCK:
                    VIDEO_CACHE_IN_PROGRESS.discard(key)

        threading.Thread(target=precache, name="video-precache-{}".format(media_id), daemon=True).start()
        count += 1
        if count >= limit:
            break


def _stories_for(client):
    tray = None
    last_error = None
    for method_name in ("get_timeline_stories", "get_stories_tray", "stories_tray", "story_tray"):
        method = getattr(client, method_name, None)
        if callable(method):
            try:
                tray = method()
                break
            except Exception as error:
                last_error = error
    if tray is None:
        following_method = getattr(client, "user_following", None)
        stories_method = getattr(client, "users_stories_gql", None)
        user_id = getattr(client, "user_id", None)
        if callable(following_method) and callable(stories_method) and user_id:
            try:
                following = following_method(user_id, amount=50)
                followings = list(following.values()) if isinstance(following, dict) else list(following)
                user_ids = [
                    int(_media_value(user, "pk") or _media_value(user, "id"))
                    for user in followings
                    if _media_value(user, "pk") or _media_value(user, "id")
                ]
                tray = stories_method(user_ids, amount=20) if user_ids else []
            except Exception as error:
                last_error = error
    if tray is None:
        method = getattr(client, "user_stories", None)
        user_id = getattr(client, "user_id", None)
        if callable(method) and user_id:
            try:
                tray = method(user_id)
            except Exception as error:
                last_error = error
    if tray is None:
        if last_error:
            raise RuntimeError("The story service could not be reached.")
        raise RuntimeError("This instagrapi version does not provide a supported Stories feed.")

    users = {}
    for entry in _items(tray):
        nested_items = _media_value(entry, "items") or _media_value(entry, "stories")
        story_items = _items(nested_items) if nested_items is not None else [entry]
        owner = _owner(entry)
        if not owner["username"] and story_items:
            owner = _owner(story_items[0])
        username = owner["username"] or "Story"
        group = users.setdefault(username, {
            "username": username,
            "profile_picture_url": owner["profile_picture_url"],
            "items": [],
        })
        for story in story_items:
            normalized = _normalize_media(story)
            normalized["caption"] = _caption(story)
            group["items"].append(normalized)
    return list(users.values())


def _current_client():
    username = _authenticated_username()
    if not username:
        return None, _json_error("Authentication required. Sign in again.", 401)
    try:
        return _client_for(username), None
    except Exception as error:
        app.logger.warning("Could not restore Instagram session: %s", error)
        return None, _json_error("The saved session is unavailable. Sign in again.", 401)


@app.post("/api/login")
def login():
    if not _login_allowed(request.remote_addr or "unknown"):
        return _json_error("Too many sign-in attempts. Try again later.", 429)
    payload = request.get_json(silent=True) or {}
    username = str(payload.get("username", "")).strip()
    password = payload.get("password")
    if not username or not isinstance(password, str) or not password:
        return _json_error("Username and password are required.", 400)
    if len(username) > 128 or len(password) > 512:
        return _json_error("The supplied credentials are too long.", 400)
    try:
        client = Client()
        client.login(username, password)
        token = secrets.token_urlsafe(32)
        _save_client(username, client, token)
    except Exception:
        app.logger.warning("Instagram sign in failed for %s", username)
        return _json_error("Instagram sign in failed. Check credentials or complete any challenge in the official app.", 401)
    return jsonify({"access_token": token, "username": username})


@app.post("/api/logout")
def logout():
    header = request.headers.get("Authorization", "")
    token = header[7:].strip() if header.startswith("Bearer ") else ""
    if not token:
        return _json_error("Authentication required.", 401)
    digest = _token_digest(token)
    with STATE_LOCK:
        username = STATE["tokens"].get(digest)
        if username is None:
            return _json_error("Authentication required.", 401)
        del STATE["tokens"][digest]
        _write_state(STATE)
    return jsonify({"success": True})


@app.get("/api/feed")
def feed():
    client, error = _current_client()
    if error:
        return error
    try:
        username = _authenticated_username()
        items, has_more, next_max_id = _take_pool_page(client, username, "feed")
        _precache_videos(items)
        return jsonify({"items": items, "has_more": has_more, "next_max_id": next_max_id})
    except Exception:
        app.logger.exception("Feed request failed")
        return _json_error("Could not load the feed. Try signing in again.", 502)


@app.get("/api/stories")
def stories():
    client, error = _current_client()
    if error:
        return error
    try:
        return jsonify({"users": _stories_for(client)})
    except Exception:
        app.logger.exception("Stories request failed")
        return _json_error("Could not load stories.", 502)


@app.get("/api/reels")
def reels():
    client, error = _current_client()
    if error:
        return error
    try:
        username = _authenticated_username()
        items, has_more, next_max_id = _take_pool_page(client, username, "reels")
        _precache_videos(items)
        return jsonify({"items": items, "has_more": has_more, "next_max_id": next_max_id})
    except Exception:
        app.logger.exception("Reels request failed")
        return _json_error("Could not load Reels.", 502)


@app.post("/api/like")
def like():
    client, error = _current_client()
    if error:
        return error
    payload = request.get_json(silent=True) or {}
    media_id = str(payload.get("media_id", "")).strip()
    if not media_id or len(media_id) > 160:
        return _json_error("A valid media_id is required.", 400)
    unlike = payload.get("unlike", False)
    if not isinstance(unlike, bool):
        return _json_error("The unlike field must be a boolean.", 400)
    try:
        if unlike:
            client.media_unlike(media_id)
        else:
            client.media_like(media_id)
        return jsonify({"success": True, "id": media_id, "has_liked": not unlike})
    except Exception:
        app.logger.exception("Like request failed")
        return _json_error("Could not like this media.", 502)


@app.post("/api/upload")
def upload():
    client, error = _current_client()
    if error:
        return error
    photo = request.files.get("photo")
    if photo is None or not photo.filename:
        return _json_error("A photo file is required.", 400)
    caption = request.form.get("caption", "")
    if len(caption) > 2200:
        return _json_error("Caption is too long.", 400)
    safe_name = secure_filename(photo.filename)
    suffix = Path(safe_name).suffix.lower()
    if suffix not in (".jpg", ".jpeg", ".png"):
        return _json_error("Upload a JPEG or PNG image.", 400)
    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(suffix=suffix, delete=False) as temporary_file:
            temporary_path = temporary_file.name
            photo.save(temporary_file)
        with Image.open(temporary_path) as image:
            if image.format not in ("JPEG", "PNG"):
                return _json_error("Upload a JPEG or PNG image.", 400)
            image.verify()
        uploaded = client.photo_upload(temporary_path, caption)
        return jsonify({"success": True, "item": _normalize_media(uploaded)})
    except Exception:
        app.logger.exception("Photo upload failed")
        return _json_error("Photo upload failed.", 502)
    finally:
        if temporary_path and os.path.exists(temporary_path):
            os.unlink(temporary_path)


def _trusted_video_url(url):
    parsed = urlparse(url or "")
    host = (parsed.hostname or "").lower()
    trusted = ("fbcdn.net", "cdninstagram.com", "instagram.com", "instagram.net")
    return parsed.scheme == "https" and any(host == suffix or host.endswith("." + suffix) for suffix in trusted)


@app.get("/api/video/<media_id>")
def video(media_id):
    if not VIDEO_ID_PATTERN.match(media_id):
        return _json_error("Invalid media id.", 400)
    try:
        expiry = int(request.args.get("expires", "0"))
    except ValueError:
        return _json_error("Invalid video signature.", 403)
    if expiry < int(time.time()) or expiry > int(time.time()) + VIDEO_URL_TTL + 60:
        return _json_error("Video URL expired.", 403)
    with STATE_LOCK:
        secret = STATE["video_secret"]
        source_url = VIDEO_SOURCES.get(media_id)
    message = "{}:{}".format(media_id, expiry).encode("utf-8")
    expected = hmac.new(secret.encode("utf-8"), message, hashlib.sha256).hexdigest()
    if not hmac.compare_digest(request.args.get("signature", ""), expected):
        return _json_error("Invalid video signature.", 403)
    if not source_url or not _trusted_video_url(source_url):
        return _json_error("Video source is unavailable.", 404)

    try:
        cached_path = _cache_video(media_id, source_url)
    except FileNotFoundError:
        return _json_error("Video conversion is unavailable: install ffmpeg on the bridge host.", 503)
    except Exception:
        app.logger.exception("Video conversion failed")
        return _json_error("Could not prepare an iPhone-compatible video.", 502)
    return send_file(str(cached_path), mimetype="video/mp4", conditional=True, max_age=3600)


@app.errorhandler(413)
def request_too_large(_error):
    return _json_error("Request is too large.", 413)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
