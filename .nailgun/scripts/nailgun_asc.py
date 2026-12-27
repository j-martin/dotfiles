"""App Store Connect's API for the nailgun scripts: a token signed with the team's `.p8` key, and JSON requests.

Signs with `openssl`, as the standard library has no ECDSA.
"""

import base64
import json
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://api.appstoreconnect.apple.com/v1"


def encode(data: bytes) -> str:
    """Returns `data` in unpadded URL-safe base64, as a JWT wants it."""
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def raw_signature(der: bytes) -> bytes:
    """Returns the DER ECDSA signature `der` as the 64 bytes of r then s that ES256 wants."""
    if der[0] != 0x30:
        raise ValueError("not a DER signature")
    index = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    parts = []
    for _ in range(2):
        if der[index] != 0x02:
            raise ValueError("not a DER integer")
        length = der[index + 1]
        value = der[index + 2 : index + 2 + length]
        parts.append(value.lstrip(b"\x00").rjust(32, b"\x00"))
        index += 2 + length
    return parts[0] + parts[1]


def token(key_path: str, key_id: str, issuer_id: str) -> str:
    """Returns a 10 minutes token for the API, signed with the key at `key_path`."""
    now = int(time.time())
    header = encode(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    payload = encode(
        json.dumps({"iss": issuer_id, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}).encode()
    )
    signing_input = f"{header}.{payload}".encode()
    der = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=signing_input,
        capture_output=True,
        check=True,
    ).stdout
    return f"{header}.{payload}.{encode(raw_signature(der))}"


def request(method: str, path: str, bearer: str, query: dict | None = None, body: dict | None = None) -> tuple[int, dict]:
    """Returns the status and JSON body (empty when it has none) of the API's answer to `method` on `path`."""
    url = f"{API}/{path}" + (f"?{urllib.parse.urlencode(query)}" if query else "")
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Authorization": f"Bearer {bearer}"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    call = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(call, timeout=30) as response:
            text = response.read()
            return response.status, json.loads(text) if text else {}
    except urllib.error.HTTPError as error:
        text = error.read()
        try:
            return error.code, json.loads(text) if text else {}
        except json.JSONDecodeError:
            return error.code, {}


def get(path: str, query: dict, bearer: str) -> tuple[int, dict]:
    """Returns the status and JSON body of the API's answer to a GET of `path`."""
    return request("GET", path, bearer, query=query)


def errors(body: dict) -> str:
    """Returns the details of the errors of an answer's `body`, one per line."""
    return "\n".join(f"{error.get('title', '')}: {error.get('detail', '')}" for error in body.get("errors", []))
