import json
import os
import re
import tempfile
import uuid
from pathlib import Path

import requests
from flask import Flask, jsonify, request, send_file
from werkzeug.utils import secure_filename

app = Flask(__name__)
app.config["MAX_CONTENT_LENGTH"] = 16 * 1024 * 1024

MOCK_MODE = os.environ.get("NYXOGRAM_MOCK_MODE", "").lower() in ("1", "true", "yes")
FIXTURE_DIR = Path(__file__).with_name("fixtures")
UPLOAD_DIR = Path(os.environ.get("UPLOAD_DIR", tempfile.gettempdir())) / "nyxogram-uploads"
API_VERSION = os.environ.get("META_GRAPH_API_VERSION", "v22.0")
MEDIA_ID_PATTERN = re.compile(r"^[A-Za-z0-9._-]{1,160}$")
_mock_likes = {}
_mock_comments = {}


def _error(code, message, status=400, retryable=False):
    return jsonify({"error": {"code": code, "message": message, "retryable": retryable}}), status


def _access_token():
    header = request.headers.get("Authorization", "")
    if not header.startswith("Bearer "):
        return None
    token = header[7:].strip()
    valid_length = 20 <= len(token) <= 4096
    if MOCK_MODE and token == "fixture-token":
        valid_length = True
    return token if valid_length else None


def _graph_url(path):
    if path.lstrip("/") == "refresh_access_token":
        return "https://graph.instagram.com/refresh_access_token"
    return "https://graph.instagram.com/{}/{}".format(API_VERSION, path.lstrip("/"))


def _graph_request(method, path, token, *, params=None, data=None, files=None):
    query = dict(params or {})
    query["access_token"] = token
    try:
        response = requests.request(method, _graph_url(path), params=query, data=data, files=files, timeout=(10, 30))
    except requests.exceptions.SSLError:
        return None, _error("tls_error", "The relay could not establish a trusted TLS connection to Meta.", 502, True)
    except requests.exceptions.RequestException:
        return None, _error("upstream_network_error", "Meta could not be reached. Retry after checking the relay connection.", 502, True)
    try:
        payload = response.json()
    except ValueError:
        payload = {}
    if response.ok and not (isinstance(payload, dict) and payload.get("error")):
        return payload, None
    upstream = payload.get("error", {}) if isinstance(payload, dict) else {}
    upstream_code = str(upstream.get("code", ""))
    status = 401 if response.status_code == 401 or upstream_code == "190" else response.status_code
    if status == 401:
        code, message = "session_expired", "The Meta access token is expired or invalid."
    elif status == 403:
        code, message = "permission_denied", "This account or access token does not have permission for this operation."
    elif status == 429:
        code, message = "rate_limited", "Meta is rate-limiting requests. Retry later."
    else:
        code, message = "upstream_error", "The official Meta API request failed."
    return None, _error(code, message, status, status == 429 or status >= 500)


def _fixture(name):
    path = FIXTURE_DIR / (name + ".json")
    with path.open("r", encoding="utf-8") as fixture_file:
        return json.load(fixture_file)


def _require_token():
    token = _access_token()
    if not token:
        return None, _error("authentication_required", "Sign in with an official Instagram access token.", 401)
    return token, None


@app.get("/health")
def health():
    return jsonify({"ok": True, "mock_mode": MOCK_MODE})


@app.post("/api/v1/auth")
def authenticate():
    payload = request.get_json(silent=True) or {}
    token = payload.get("access_token")
    if not isinstance(token, str) or (not 20 <= len(token) <= 4096 and not (MOCK_MODE and token == "fixture-token")):
        return _error("invalid_request", "A valid official access token is required.")
    if MOCK_MODE and token == "fixture-token":
        return jsonify({"id": "fixture-user", "username": "fixture", "account_type": "MOCK"})
    profile, error = _graph_request("GET", "/me", token, params={"fields": "user_id,username,account_type"})
    if error:
        return error
    return jsonify({
        "id": str(profile.get("user_id") or profile.get("id") or ""),
        "username": profile.get("username", ""),
        "account_type": profile.get("account_type", ""),
    })


@app.post("/api/v1/auth/refresh")
def refresh_auth():
    token, error = _require_token()
    if error:
        return error
    if MOCK_MODE and token == "fixture-token":
        return jsonify({"access_token": token, "expires_in": 5184000})
    payload, error = _graph_request(
        "GET", "/refresh_access_token", token,
        params={"grant_type": "ig_refresh_token"},
    )
    if error:
        return error
    return jsonify({"access_token": payload.get("access_token", ""), "expires_in": payload.get("expires_in", 0)})


@app.post("/api/v1/auth/logout")
def logout():
    return jsonify({"success": True})


@app.get("/api/v1/feed")
def feed():
    if not MOCK_MODE:
        return _error("unsupported_feature", "Meta's documented API does not expose a general home-feed endpoint. Fixture mode is available for UI testing.", 501)
    return jsonify(_fixture("feed"))


@app.get("/api/v1/story")
def stories():
    if not MOCK_MODE:
        return _error("unsupported_feature", "Meta's documented API does not expose a general Stories tray endpoint. Fixture mode is available for UI testing.", 501)
    return jsonify(_fixture("stories"))


@app.get("/api/v1/reels")
def reels():
    if not MOCK_MODE:
        return _error("unsupported_feature", "Meta's documented API does not expose general Reels browsing. Fixture mode is available for UI testing.", 501)
    return jsonify(_fixture("reels"))


@app.post("/api/v1/like")
def like():
    payload = request.get_json(silent=True) or {}
    media_id = str(payload.get("media_id", "")).strip()
    if not MEDIA_ID_PATTERN.fullmatch(media_id):
        return _error("invalid_request", "A valid media_id is required.")
    unlike = payload.get("unlike", False)
    if not isinstance(unlike, bool):
        return _error("invalid_request", "The unlike field must be a boolean.")
    if MOCK_MODE:
        _mock_likes[media_id] = not unlike
        return jsonify({"success": True, "id": media_id, "has_liked": not unlike})
    return _error("unsupported_feature", "The documented Instagram API does not provide a general like/unlike endpoint.", 501)


@app.route("/api/v1/comments/<media_id>", methods=["GET", "POST"])
def comments(media_id):
    if not MEDIA_ID_PATTERN.fullmatch(media_id):
        return _error("invalid_request", "A valid media_id is required.")
    if MOCK_MODE:
        if request.method == "GET":
            return jsonify({"items": _mock_comments.get(media_id, [])})
        payload = request.get_json(silent=True) or {}
        text = payload.get("text", "")
        if not isinstance(text, str) or not text.strip() or len(text) > 2200:
            return _error("invalid_request", "Comment text must contain 1-2200 characters.")
        comment = {"id": str(uuid.uuid4()), "text": text.strip(), "username": "fixture"}
        _mock_comments.setdefault(media_id, []).append(comment)
        return jsonify(comment), 201
    token, error = _require_token()
    if error:
        return error
    if request.method == "GET":
        result, error = _graph_request("GET", "/{}/comments".format(media_id), token, params={"fields": "id,text,username,timestamp"})
        return error or jsonify({"items": result.get("data", [])})
    payload = request.get_json(silent=True) or {}
    text = payload.get("text", "")
    if not isinstance(text, str) or not text.strip() or len(text) > 2200:
        return _error("invalid_request", "Comment text must contain 1-2200 characters.")
    result, error = _graph_request("POST", "/{}/comments".format(media_id), token, data={"message": text.strip()})
    return error or (jsonify(result), 201)


@app.get("/api/v1/profile")
def profile():
    if MOCK_MODE and _access_token() == "fixture-token":
        return jsonify({"id": "fixture-user", "username": "fixture", "account_type": "MOCK", "media_count": 0})
    token, error = _require_token()
    if error:
        return error
    result, error = _graph_request("GET", "/me", token, params={"fields": "user_id,username,account_type,media_count"})
    return error or jsonify(result)


@app.get("/api/v1/media/<media_id>")
def media(media_id):
    if not MEDIA_ID_PATTERN.fullmatch(media_id):
        return _error("invalid_request", "A valid media_id is required.")
    if MOCK_MODE:
        return _error("media_unavailable", "This media is not present in the local fixtures.", 404)
    token, error = _require_token()
    if error:
        return error
    result, error = _graph_request(
        "GET", "/{}".format(media_id), token,
        params={"fields": "id,media_type,media_url,thumbnail_url,caption,like_count"},
    )
    if error:
        return error
    base_url = os.environ.get("PUBLIC_BASE_URL", "").rstrip("/") or request.url_root.rstrip("/")
    media_type = str(result.get("media_type", "IMAGE")).upper()
    return jsonify({
        "id": str(result.get("id", media_id)),
        "caption": result.get("caption", ""),
        "image_url": result.get("thumbnail_url") or result.get("media_url") or "",
        "video_url": result.get("media_url", "") if media_type == "VIDEO" else "",
        "media_type": "video" if media_type == "VIDEO" else "photo",
        "like_count": result.get("like_count", 0),
        "has_liked": False,
        "relay_origin": base_url,
    })


@app.post("/api/v1/upload")
def upload():
    if MOCK_MODE:
        if "photo" not in request.files:
            return _error("invalid_request", "A photo file is required.")
        return jsonify({"success": True, "item": {"id": "fixture-upload", "caption": request.form.get("caption", "")}})
    token, error = _require_token()
    if error:
        return error
    photo = request.files.get("photo")
    caption = request.form.get("caption", "")
    if photo is None or not photo.filename:
        return _error("invalid_request", "A photo file is required.")
    if len(caption) > 2200:
        return _error("invalid_request", "Caption is too long.")
    filename = secure_filename(photo.filename)
    suffix = Path(filename).suffix.lower()
    if suffix not in (".jpg", ".jpeg", ".png"):
        return _error("invalid_request", "Upload a JPEG or PNG image.")
    data = photo.read()
    if (suffix in (".jpg", ".jpeg") and not data.startswith(b"\xff\xd8\xff")) or \
       (suffix == ".png" and not data.startswith(b"\x89PNG\r\n\x1a\n")):
        return _error("invalid_request", "The uploaded file is not a valid JPEG or PNG image.")
    base_url = os.environ.get("PUBLIC_BASE_URL", "").rstrip("/")
    if not base_url.startswith("https://"):
        return _error("configuration_error", "Set PUBLIC_BASE_URL to the relay's public HTTPS origin before enabling publishing.", 503)
    asset_id = uuid.uuid4().hex
    UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    asset_path = UPLOAD_DIR / (asset_id + suffix)
    asset_path.write_bytes(data)
    try:
        media, error = _graph_request(
            "POST", "/me/media", token,
            data={"image_url": "{}/api/v1/public-upload/{}".format(base_url, asset_id), "caption": caption},
        )
        if error:
            return error
        creation_id = media.get("id")
        published, error = _graph_request("POST", "/me/media_publish", token, data={"creation_id": creation_id})
        return error or jsonify({"success": True, "item": published})
    finally:
        try:
            asset_path.unlink()
        except FileNotFoundError:
            pass


@app.get("/api/v1/public-upload/<asset_id>")
def public_upload(asset_id):
    if not re.fullmatch(r"[a-f0-9]{32}", asset_id):
        return _error("not_found", "The uploaded media is unavailable.", 404)
    matches = list(UPLOAD_DIR.glob(asset_id + ".*"))
    if len(matches) != 1:
        return _error("not_found", "The uploaded media is unavailable.", 404)
    return send_file(str(matches[0]), conditional=True, max_age=60)


@app.errorhandler(413)
def request_too_large(_error):
    return _error("request_too_large", "The request exceeds the 16 MB limit.", 413)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", "5000")))
