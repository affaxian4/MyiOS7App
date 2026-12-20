import os
from unittest.mock import patch

os.environ["NYXOGRAM_MOCK_MODE"] = "1"

import server as relay

app = relay.app


client = app.test_client()
assert client.get("/health").get_json() == {"ok": True, "mock_mode": True}

auth = client.post("/api/v1/auth", json={"access_token": "fixture-token"})
assert auth.status_code == 200, auth.get_json()
assert auth.get_json()["username"] == "fixture"

headers = {"Authorization": "Bearer fixture-token"}
assert client.get("/api/v1/feed", headers=headers).get_json()["items"] == []
assert client.get("/api/v1/story", headers=headers).get_json()["users"] == []
assert client.get("/api/v1/reels", headers=headers).get_json()["items"] == []
assert client.get("/api/v1/profile", headers=headers).status_code == 200

like = client.post("/api/v1/like", headers=headers, json={"media_id": "fixture-post", "unlike": False})
assert like.status_code == 200 and like.get_json()["has_liked"] is True
comment = client.post("/api/v1/comments/fixture-post", headers=headers, json={"text": "fixture comment"})
assert comment.status_code == 201
assert client.get("/api/v1/comments/fixture-post", headers=headers).get_json()["items"][0]["text"] == "fixture comment"
invalid_comment = client.post("/api/v1/comments/fixture-post", headers=headers, json={"text": " "})
assert invalid_comment.status_code == 400

relay.MOCK_MODE = False
unsupported = client.get("/api/v1/feed")
assert unsupported.status_code == 501
assert unsupported.get_json()["error"]["code"] == "unsupported_feature"


class GraphResponse:
    def __init__(self, payload, status=200):
        self.payload = payload
        self.status_code = status
        self.ok = 200 <= status < 300

    def json(self):
        return self.payload


token = "official-test-token-1234567890"


def graph_response(method, url, **kwargs):
    if url.endswith("/me"):
        return GraphResponse({"user_id": "42", "username": "creator", "account_type": "BUSINESS"})
    if url.endswith("/42/comments") and method == "GET":
        return GraphResponse({"data": [{"id": "c1", "text": "hello"}]})
    if url.endswith("/42/comments") and method == "POST":
        return GraphResponse({"id": "c2", "text": kwargs["data"]["message"]}, 200)
    if url.endswith("/refresh_access_token"):
        return GraphResponse({"access_token": "rotated-test-token-123456", "expires_in": 5184000})
    return GraphResponse({"error": {"code": 190}}, 400)


headers = {"Authorization": "Bearer " + token}
with patch.object(relay.requests, "request", side_effect=graph_response) as upstream:
    live_auth = client.post("/api/v1/auth", json={"access_token": token})
    assert live_auth.status_code == 200 and live_auth.get_json()["username"] == "creator"
    assert "/v22.0/me" in upstream.call_args.args[1]
    live_profile = client.get("/api/v1/profile", headers=headers)
    assert live_profile.status_code == 200 and live_profile.get_json()["user_id"] == "42"
    live_comments = client.get("/api/v1/comments/42", headers=headers)
    assert live_comments.get_json()["items"][0]["text"] == "hello"
    posted_comment = client.post("/api/v1/comments/42", headers=headers, json={"text": "new comment"})
    assert posted_comment.status_code == 201 and posted_comment.get_json()["text"] == "new comment"
    refreshed = client.post("/api/v1/auth/refresh", headers=headers)
    assert refreshed.get_json()["access_token"] == "rotated-test-token-123456"

with patch.object(relay.requests, "request", return_value=GraphResponse({"error": {"code": 190}}, 400)):
    expired = client.get("/api/v1/profile", headers=headers)
    assert expired.status_code == 401
    assert expired.get_json()["error"]["code"] == "session_expired"

with patch.object(relay.requests, "request", side_effect=relay.requests.exceptions.SSLError("test TLS failure")):
    tls_failure = client.get("/api/v1/profile", headers=headers)
    assert tls_failure.status_code == 502
    assert tls_failure.get_json()["error"]["code"] == "tls_error"

print("Nyxogram fixture check passed: fixtures, auth, profile, comments, token refresh, and expiry translation.")
