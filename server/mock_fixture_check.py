import json
import io
import os
import tempfile
from pathlib import Path
from urllib.parse import parse_qs, urlparse
from unittest.mock import patch

from PIL import Image

FIXTURE_PATH = Path(__file__).resolve().parents[1] / "tests" / "fixtures" / "feed.json"
TEMP_DIRECTORY = tempfile.TemporaryDirectory(prefix="myios7app-fixture-")
os.environ["SESSION_FILE"] = str(Path(TEMP_DIRECTORY.name) / "session.json")
os.environ["VIDEO_CACHE_DIR"] = str(Path(TEMP_DIRECTORY.name) / "cache")

import server as bridge


with FIXTURE_PATH.open("r", encoding="utf-8") as fixture_file:
    FEED_FIXTURE = json.load(fixture_file)


class FixtureClient:
    login_error = None
    fail_feed = False

    def __init__(self):
        self.user_id = "fixture-user-id"

    def login(self, username, password):
        if self.login_error:
            raise self.login_error

    def get_settings(self):
        return {"cookies": {"ds_user_id": self.user_id}}

    def set_settings(self, settings):
        self.user_id = settings["cookies"]["ds_user_id"]

    def get_timeline_feed(self, max_id=None):
        if self.fail_feed:
            raise LoginRequired("login_required")
        return FEED_FIXTURE

    def user_id_from_username(self, username):
        return "fixture-creator-id"

    def user_medias(self, user_id, amount=20):
        return []

    def user_clips(self, user_id, amount=20):
        return []


class LoginRequired(Exception):
    pass


class ChallengeRequired(Exception):
    pass


class FixtureImageResponse:
    headers = {"Content-Type": "image/jpeg"}
    url = "https://cdninstagram.com/fixture-photo.jpg"

    def __init__(self, content):
        self.content = content

    def raise_for_status(self):
        return None

    def iter_content(self, chunk_size):
        yield self.content

    def close(self):
        return None


def main():
    bridge.Client = FixtureClient
    bridge.app.config["TESTING"] = True
    http = bridge.app.test_client()

    login = http.post("/api/login", json={"username": "fixture", "password": "fixture-password"})
    assert login.status_code == 200, login.get_data(as_text=True)
    auth = {"Authorization": "Bearer " + login.get_json()["access_token"]}

    feed = http.get("/api/feed", headers=auth)
    assert feed.status_code == 200, feed.get_data(as_text=True)
    payload = feed.get_json()
    assert payload["has_more"] is True
    assert payload["next_max_id"] == "fixture-next-page"
    assert [item["caption"] for item in payload["items"]] == ["Fixture photo", "Fixture video"]
    assert payload["items"][0]["image_url"].startswith("http")
    assert payload["items"][1]["video_url"].startswith("http")

    refreshed = http.get("/api/media/fixture-video-2", headers=auth)
    assert refreshed.status_code == 200
    assert "/api/video/fixture-video-2?" in refreshed.get_json()["video_url"]
    assert "/api/image/fixture-video-2?" in refreshed.get_json()["image_url"]

    source = io.BytesIO()
    Image.new("RGB", (4, 4), "red").save(source, format="JPEG")
    image_url = urlparse(payload["items"][0]["image_url"])
    query = {key: values[0] for key, values in parse_qs(image_url.query).items()}
    with patch.object(bridge.requests, "get", return_value=FixtureImageResponse(source.getvalue())):
        image = http.get(image_url.path, query_string=query)
    assert image.status_code == 200
    assert image.mimetype == "image/jpeg"

    FixtureClient.login_error = ChallengeRequired("two-factor verification challenge")
    challenged_login = http.post("/api/login", json={"username": "fixture", "password": "bad"})
    assert challenged_login.status_code == 428
    assert challenged_login.get_json()["error"]["code"] == "challenge_required"
    assert bridge._upstream_error(bridge.requests.exceptions.SSLError("TLS handshake failed"))[0] == "upstream_network_error"
    assert bridge._upstream_error(Exception("too many requests"))[0] == "rate_limited"
    FixtureClient.login_error = None

    FixtureClient.fail_feed = True
    expired_login = http.post("/api/login", json={"username": "fixture-expired", "password": "fixture-password"})
    assert expired_login.status_code == 200
    expired_auth = {"Authorization": "Bearer " + expired_login.get_json()["access_token"]}
    expired = http.get("/api/feed", headers=expired_auth)
    assert expired.status_code == 401
    assert expired.get_json()["error"]["code"] == "session_expired"
    assert http.get("/api/feed", headers=expired_auth).status_code == 401

    print("Mock fixture check passed: feed normalization, cursor, image/video proxy, URL refresh, challenge and session expiry.")


if __name__ == "__main__":
    try:
        main()
    finally:
        TEMP_DIRECTORY.cleanup()
