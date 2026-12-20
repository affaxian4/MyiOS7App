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

## Legacy iOS build

The root Theos project targets armv7 with an iOS 6.0 deployment target and uses manual UIKit layouts, `NSURLConnection`, and `MPMoviePlayerController`. Configure the server URL on the login screen, for example `http://192.168.1.100:5000` on a trusted LAN or your bridge's HTTPS URL. Install TLSFix and the needed root certificate on a device before using a cloud HTTPS bridge.

GitHub Actions installs Theos and the iPhoneOS 7.1 SDK on Ubuntu, builds the app, and publishes `Instamiko.ipa` as the `Instamiko` workflow artifact. The output is unsigned and must be signed with a suitable certificate/profile before normal device installation.
