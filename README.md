# Nyxogram 1.0.0

Nyxogram is an unofficial legacy Objective-C client with a developer-hosted relay. The iOS app sends versioned JSON requests only to the configured relay; it does not collect Instagram passwords or implement Instagram's private endpoints. Direct Messages are intentionally not included.

## Supported API boundary

The relay uses Instagram's documented Graph API with a professional (Creator or Business) account and an official access token. It supports token verification, profile lookup, comment reads/posts for media the account may manage, and photo publishing. A general home feed, Stories tray, Reels discovery, and general like/unlike actions are not exposed by the documented API. Nyxogram keeps Feed, Stories, and Reels screens fixture-driven for local UI testing; live unsupported actions return a structured `unsupported_feature` error rather than scraping private endpoints.

The iOS client never receives or stores the account password. Obtain an access token through Meta's official OAuth/developer flow, paste it into Nyxogram, and the app stores it in Keychain with `kSecAttrAccessibleAfterFirstUnlock`. A confirmed expired-token response clears the saved token; transport/TLS errors and permission/scope failures do not.

## Relay configuration

Install and run from the repository root:

```sh
python3 -m venv .venv
. .venv/bin/activate
pip install -r server/requirements.txt
NYXOGRAM_MOCK_MODE=1 python server/server.py
```

In Windows PowerShell, activate with `.venv\Scripts\Activate.ps1` and set mock mode with `$env:NYXOGRAM_MOCK_MODE="1"`. For production, deploy the `server/` directory; its `Procfile` uses `gunicorn server:app`. Configure:

| Variable | Purpose |
| --- | --- |
| `PORT` | Port assigned by the hosting provider |
| `META_GRAPH_API_VERSION` | Versioned Graph API path, default `v22.0`; set to a version currently enabled for your Meta app |
| `PUBLIC_BASE_URL` | Public HTTPS origin required for Instagram to fetch an uploaded image during publishing |
| `UPLOAD_DIR` | Temporary staging directory for photo publishing |
| `NYXOGRAM_MOCK_MODE` | Set to `1` only for local fixture tests; never enable on a public production relay |

The relay accepts the official Meta token as a bearer token, validates it at `/api/v1/auth`, and forwards only documented Graph API calls. Do not log request authorization headers. Restrict relay access and use HTTPS. The image-upload staging route uses an unpredictable one-time identifier and removes the staged file after publishing.

Versioned routes include `POST /api/v1/auth`, `POST /api/v1/auth/refresh`, `POST /api/v1/auth/logout`, `GET /api/v1/profile`, `GET /api/v1/comments/<media_id>`, `POST /api/v1/comments/<media_id>`, and `POST /api/v1/upload`. Fixture routes are `GET /api/v1/feed`, `/api/v1/story`, and `/api/v1/reels`; live requests to unsupported timelines return `501 unsupported_feature`. General likes are not supported by the documented API and likewise return `unsupported_feature`. Errors use `{"error":{"code":"...","message":"...","retryable":true|false}}`.

## TLS for older clients

`NSURLConnection` uses the operating system's normal CFNetwork TLS negotiation; Nyxogram does not pin a TLS version or cipher. Configure the reverse proxy independently. Prefer TLS 1.2/1.3 and a current certificate chain:

```nginx
ssl_protocols TLSv1.2 TLSv1.3;
ssl_prefer_server_ciphers on;
ssl_ciphers HIGH:!aNULL:!MD5;
```

Do not enable TLS 1.1 on the public listener. If a legacy-device development test genuinely requires it, use a separate listener bound to a private interface, allow-list the test device, and enable TLS 1.1 only in that isolated configuration; disable it again after testing. TLS 1.1 is deprecated and must not be a production fallback.

Verify the normal public handshake and chain (replace the hostname and CA bundle):

```sh
openssl s_client -connect relay.example.com:443 -servername relay.example.com -tls1_2 -verify_return_error -CAfile /path/to/ca-bundle.crt </dev/null
```

For an explicitly isolated legacy test listener only:

```sh
openssl s_client -connect 192.168.1.100:8443 -servername relay.example.com -tls1_1 -verify_return_error -CAfile /path/to/ca-bundle.crt </dev/null
```

APIClient maps certificate/protocol failures to `tls_error`, transient connectivity to `network_error`, expired tokens to `session_expired`, and permission/scope errors separately.

## Fixture and build verification

From the repository root:

```sh
python3 -m py_compile server/server.py server/mock_fixture_check.py
python3 server/mock_fixture_check.py
ruby -e 'require "yaml"; YAML.load_file(".github/workflows/build.yml")'
git diff --check
```

The fixture check uses Flask's test client and never contacts Meta. Build the armv7 app locally with Theos and the iPhoneOS SDK installed:

```sh
make clean all
```

GitHub Actions runs the Theos build and publishes the unsigned `Nyxogram.ipa` artifact. Install/sign it with a suitable certificate and provisioning profile before normal device installation. The deployment target remains iOS 6.0: the existing app uses Objective-C collection subscripting and other iOS 6-era APIs. The app uses manual frames, UIKit, `NSURLConnection`, and `MPMoviePlayerController`, with pull-to-refresh guarded at runtime. Supporting iOS 5 would require a separate compatibility pass replacing those runtime APIs.
