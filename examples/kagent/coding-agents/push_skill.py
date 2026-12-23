"""Build a skill folder into a one-layer OCI image, push it, and print its digest.

The image is a tar of the folder with SKILL.md at its root, built with fixed timestamps
and modes, so the same folder always gives the same digest. No docker or oras needed:
only the Python standard library.

    python3 push_skill.py <skill folder> <registry host> <repository> [tag]
    python3 push_skill.py skills/tdd ghcr.io my-org/coding-skills tdd

The tag (default: the folder's name) keeps the image from being removed by registry
cleanup rules for untagged images; the Agents pin the digest, never the tag.

Credentials come from SKILL_REGISTRY_USER and SKILL_REGISTRY_PASSWORD and are never
printed. Without SKILL_REGISTRY_PASSWORD the push is anonymous. Both a registry that
takes Basic auth directly (ECR: user AWS, password from aws ecr get-login-password) and
one that answers with a Bearer token challenge (GHCR, Docker Hub, Harbor) work.
"""

from __future__ import annotations

import base64
import gzip
import hashlib
import io
import json
import os
import re
import sys
import tarfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

LAYER_TYPE = "application/vnd.oci.image.layer.v1.tar+gzip"
CONFIG_TYPE = "application/vnd.oci.image.config.v1+json"
MANIFEST_TYPE = "application/vnd.oci.image.manifest.v1+json"


def sha256(data: bytes) -> str:
    return "sha256:" + hashlib.sha256(data).hexdigest()


def skill_files(folder: Path) -> list[Path]:
    """Regular files only: no symlinks (they can point outside the folder), no dotfiles
    or dot folders (.git, .env), no __pycache__."""
    files = []
    for path in folder.rglob("*"):
        parts = path.relative_to(folder).parts
        if any(part.startswith(".") or part == "__pycache__" for part in parts):
            continue
        if any((folder / Path(*parts[: i + 1])).is_symlink() for i in range(len(parts))):
            continue
        if path.is_file():
            files.append(path)
    return sorted(files)


def layer_tar(folder: Path) -> bytes:
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w", format=tarfile.PAX_FORMAT) as tar:
        for path in skill_files(folder):
            data = path.read_bytes()
            info = tarfile.TarInfo(path.relative_to(folder).as_posix())
            info.size = len(data)
            info.mode = 0o755 if path.stat().st_mode & 0o100 else 0o644
            info.mtime = 0
            tar.addfile(info, io.BytesIO(data))
    return buffer.getvalue()


def build(folder: Path) -> tuple[bytes, bytes, bytes]:
    """(layer blob, config blob, manifest) for the folder."""
    raw = layer_tar(folder)
    layer = gzip.compress(raw, mtime=0)
    config = json.dumps(
        {"architecture": "amd64", "os": "linux", "config": {}, "rootfs": {"type": "layers", "diff_ids": [sha256(raw)]}},
        sort_keys=True,
    ).encode()
    manifest = json.dumps(
        {
            "schemaVersion": 2,
            "mediaType": MANIFEST_TYPE,
            "config": {"mediaType": CONFIG_TYPE, "digest": sha256(config), "size": len(config)},
            "layers": [{"mediaType": LAYER_TYPE, "digest": sha256(layer), "size": len(layer)}],
        },
        sort_keys=True,
    ).encode()
    return layer, config, manifest


def error_codes(error: urllib.error.HTTPError) -> str:
    """The codes of an OCI error body, such as DENIED or NAME_UNKNOWN; never the raw body."""
    try:
        errors = json.loads(error.read(65536)).get("errors") or []
        return " ".join(str(e.get("code")) for e in errors if isinstance(e, dict) and re.fullmatch(r"[A-Z_]+", str(e.get("code"))))
    except (ValueError, AttributeError, OSError):
        return ""


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """urllib would repeat the Authorization header on a redirect to any host."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(NoRedirect)


class Registry:
    """Just enough of the OCI distribution API to push blobs and a manifest."""

    def __init__(self, host: str, repository: str) -> None:
        self.base = host if "://" in host else f"https://{host}"
        self.repository = repository
        password = os.environ.get("SKILL_REGISTRY_PASSWORD")
        user = os.environ.get("SKILL_REGISTRY_USER", "")
        if password and urllib.parse.urlsplit(self.base).scheme != "https":
            raise SystemExit(f"refusing to send registry credentials to {self.base}: not https")
        self.basic = "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode() if password else None
        self.auth = self.basic

    def request(self, method: str, url: str, body: bytes | None = None, content_type: str | None = None):
        url = urllib.parse.urljoin(self.base, url)
        # An upload Location may point at another host (blob storage), or at http:// on the
        # registry's own host; neither gets the credential.
        target, base = urllib.parse.urlsplit(url), urllib.parse.urlsplit(self.base)
        same_host = (target.scheme, target.netloc) == (base.scheme, base.netloc)
        for attempt in range(2):
            req = urllib.request.Request(url, data=body, method=method)
            if content_type:
                req.add_header("Content-Type", content_type)
            if self.auth and same_host:
                req.add_header("Authorization", self.auth)
            try:
                return OPENER.open(req, timeout=60)
            except urllib.error.HTTPError as e:
                challenge = e.headers.get("WWW-Authenticate", "")
                if e.code == 401 and attempt == 0 and challenge.startswith("Bearer "):
                    self.auth = "Bearer " + self.token(challenge)
                    continue
                if method == "HEAD" and e.code == 404:
                    return None
                if method == "HEAD" and 300 <= e.code < 400:
                    return e  # redirected to blob storage: the blob exists

                # Only the OCI error codes: a registry or proxy may echo the request, credential included.
                raise SystemExit(f"{method} {url}: HTTP {e.code} {error_codes(e)}".rstrip()) from None
        raise SystemExit(f"{method} {url}: still unauthorized after the token exchange")

    def token(self, challenge: str) -> str:
        fields = dict(re.findall(r'(\w+)="([^"]*)"', challenge))
        realm = fields.get("realm", "")
        # The registry chooses the token service, which may be another host (Docker Hub's
        # is auth.docker.io). Credentials go there only over https.
        if self.basic and urllib.parse.urlsplit(realm).scheme != "https":
            raise SystemExit(f"refusing to send registry credentials to token service {realm!r}: not https")
        print(f"token from {urllib.parse.urlsplit(realm).netloc}", file=sys.stderr)
        query = {k: fields[k] for k in ("service", "scope") if k in fields}
        query.setdefault("scope", f"repository:{self.repository}:pull,push")
        req = urllib.request.Request(realm + "?" + urllib.parse.urlencode(query))
        if self.basic:
            req.add_header("Authorization", self.basic)
        with OPENER.open(req, timeout=60) as response:
            answer = json.load(response)
        return answer.get("token") or answer["access_token"]

    def push_blob(self, blob: bytes) -> None:
        digest = sha256(blob)
        head = self.request("HEAD", f"/v2/{self.repository}/blobs/{digest}")
        if head:
            head.close()
            return
        with self.request("POST", f"/v2/{self.repository}/blobs/uploads/", b"") as response:
            location = response.headers["Location"]
        separator = "&" if "?" in location else "?"
        self.request("PUT", f"{location}{separator}digest={digest}", blob, "application/octet-stream").close()

    def push_manifest(self, manifest: bytes, tag: str) -> str:
        self.request("PUT", f"/v2/{self.repository}/manifests/{tag}", manifest, MANIFEST_TYPE).close()
        return sha256(manifest)


def main() -> None:
    if len(sys.argv) not in (4, 5):
        sys.exit(__doc__)
    folder, host, repository = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
    tag = sys.argv[4] if len(sys.argv) == 5 else folder.resolve().name
    skill_md = folder / "SKILL.md"
    if not skill_md.is_file() or skill_md.is_symlink():
        sys.exit(f"{folder} has no SKILL.md (a symlink does not count: the image leaves symlinks out)")
    layer, config, manifest = build(folder)
    registry = Registry(host, repository)
    registry.push_blob(layer)
    registry.push_blob(config)
    print(registry.push_manifest(manifest, tag))


if __name__ == "__main__":
    main()
