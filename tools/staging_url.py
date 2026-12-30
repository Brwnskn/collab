"""Validate the explicitly supplied staging API origin before a test build.

No automatic deployment, credentials, or billing changes. Only the URL is
embedded into the app. Use an isolated, owner-approved staging server.
"""
import sys
from urllib.parse import urlsplit


def validate(raw: str) -> str:
    if not raw or raw != raw.strip() or any(c.isspace() or ord(c) < 32 for c in raw):
        raise ValueError("provide a staging HTTPS origin")
    try:
        url = urlsplit(raw)
        port = url.port
    except ValueError as e:
        raise ValueError("invalid staging origin") from e
    if (url.scheme != "https" or not url.hostname or "." not in url.hostname
            or url.username is not None or url.password is not None
            or url.path not in ("", "/") or url.query or url.fragment
            or "\\" in raw or (port is not None and not 1 <= port <= 65535)):
        raise ValueError("use an HTTPS origin, without credentials, path, query or fragment")
    return raw.rstrip("/")


if __name__ == "__main__":
    try:
        print(validate(sys.argv[1] if len(sys.argv) == 2 else ""))
    except ValueError as e:
        print(str(e), file=sys.stderr)
        sys.exit(1)
