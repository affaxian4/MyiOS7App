# MyiOS7App

A legacy iOS client and Python bridge with a small, normalized JSON contract. The iOS app talks only to the bridge; the bridge uses `instagrapi` to communicate with Instagram. This reduces coupling in the app, but it cannot guarantee that Instagram's private endpoints, login checks, or account policies will remain compatible.

## Bridge server

Run it locally from the `server` directory:

```sh
python -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
python server.py
```

The bridge listens on port 5000 by default. On Windows, activate the virtual environment with `.venv\Scripts\activate` and run the same `pip` and `python` commands. Deploy from the `server` directory on a compatible Python host; its `Procfile` runs `gunicorn server:app`. Set `PORT` as supplied by the host. For hosted deployment, set `PUBLIC_BASE_URL` to the externally reachable HTTPS origin and install the `ffmpeg` executable on the host. Story and Reel video links are signed, short-lived bridge URLs; the bridge downloads and transcodes the source to H.264 Baseline, yuv420p MP4 for legacy hardware. Video playback returns an explicit error if ffmpeg is unavailable.

`server/session.json` contains authenticated Instagram session material and bridge-token hashes. It is created with restrictive file permissions and is excluded from Git. Keep it on persistent private storage if sessions must survive redeployments; do not commit, publish, or share it. The bridge has no administrative controls or tenant quotas: deploy a private instance for accounts you control, use HTTPS for cloud access, and do not expose credentials over public HTTP. The app stores the Instagram password and bridge token in iOS Keychain; only the server URL and username are kept in preferences. Local HTTP is supported for trusted LAN development.

The API is:

| Method and path | Purpose |
| --- | --- |
| `POST /api/login` | Accept `username` and `password`, return a bearer token |
| `GET /api/feed` | Return the next normalized feed page as `items`, with `has_more` and `next_max_id` |
| `GET /api/stories` | Return normalized story `users` and their `items` |
| `GET /api/reels` | Return the next normalized Reel page as `items`, with `has_more` and `next_max_id` |
| `POST /api/like` | Accept a `media_id` and optional boolean `unlike` to like or unlike it |
| `POST /api/upload` | Accept multipart `photo` and `caption` |
| `POST /api/logout` | Revoke the current bearer token |

Authenticated API calls use `Authorization: Bearer <access_token>`. Instagram may require interactive verification, and `instagrapi` method availability can change; server errors are returned as JSON rather than being hidden by the app.

Bridge failures use a stable error object: `error.code`, `error.message`, and `error.retryable`. Common codes include `challenge_required`, `authentication_required`, `session_expired`, `rate_limited`, `upstream_network_error`, and `upstream_error`. `GET /api/media/<id>` refreshes signed image/video URLs for a previously returned item. Normalized images and videos are proxied under signed `/api/image/<id>` and `/api/video/<id>` URLs.

## Local verification and fixtures

Run the backend fixture check from the repository root after installing the server requirements:

```sh
python -m venv .venv
. .venv/bin/activate
pip install -r server/requirements.txt
python server/mock_fixture_check.py
```

The check uses `tests/fixtures/feed.json` with a fake `instagrapi` client and a temporary session/cache directory; it exercises normalization, pagination metadata, signed media proxy/refresh, challenge responses, and expired-session invalidation without contacting Instagram. `APIClient` also accepts in-memory JSON fixtures via `+[APIClient setMockResponses:]`: keys are API paths such as `/api/feed`; values are JSON response objects, or `{ "_status": 429, "_body": { "error": { "code": "rate_limited", "message": "Retry later", "retryable": true } } }` for error cases. Pass `nil` to restore live networking.

Check source formatting/configuration with `git diff --check`, `python -m py_compile server/server.py server/mock_fixture_check.py`, and `ruby -e 'require "yaml"; YAML.load_file(".github/workflows/build.yml")'`. Build locally with Theos and the iPhoneOS 7.1 SDK installed using `make clean all`; the same armv7 compile and IPA packaging is exercised by `.github/workflows/build.yml`.

## Legacy iOS build

The root Theos project targets armv7 with an iOS 6.0 deployment target and uses manual UIKit layouts, `NSURLConnection`, and `MPMoviePlayerController`. Configure the server URL on the login screen, for example `http://192.168.1.100:5000` on a trusted LAN or your bridge's HTTPS URL. Install TLSFix and the needed root certificate on a device before using a cloud HTTPS bridge.

GitHub Actions installs Theos and the iPhoneOS 7.1 SDK on Ubuntu, builds the app, and publishes `Instamiko 2.ipa` as the `Instamiko 2` workflow artifact. The output is unsigned and must be signed with a suitable certificate/profile before normal device installation.
