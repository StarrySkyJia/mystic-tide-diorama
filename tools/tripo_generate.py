# -*- coding: utf-8 -*-
"""Generate a raw Tripo v3 model and download it for the local pixel pipeline.

This is an offline asset-authoring tool, never a runtime dependency of the
Godot game. It uses only the Python standard library and reads the API key
from the TRIPO_API_KEY environment variable.

Typical use (from the project root):
    python tools/tripo_generate.py text \\
        --prompt "a small weathered stone shrine overgrown with moss" \\
        --out tools_out/tripo_raw/shrine.glb

    python tools/tripo_generate.py image \\
        --image docs/reference/concept.png \\
        --out tools_out/tripo_raw/shrine_from_concept.glb

    python tools/tripo_generate.py fetch --task-id <task_id>

Tripo generation is asynchronous: POST creates a task, GET /tasks/{id} is
polled until terminal state, then output.model_url is downloaded without the
Authorization header (it is a temporary signed URL).

The downloaded GLB is the raw Tripo asset. It is intentionally stored under
tools_out/ (git-ignored). To ship it in this pixel-art diorama project, pass
it through the Blender weld/decimate/palette pipeline to produce a new
assets/<name>_pixel.glb; see README.md.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
DEFAULT_BASE_URL = "https://openapi.tripo3d.com/v3"
DEFAULT_MODEL = "v3.5-20261108"
RAW_DIR = ROOT / "tools_out" / "tripo_raw"
MAX_IMAGE_BYTES = 20 * 1024 * 1024
IMAGE_MIME = {
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".webp": "image/webp",
}
FAILED_STATUSES = {"failed", "cancelled", "banned", "expired"}
USER_AGENT = "mystic-tide-tripo-asset-tool/1.0"


class TripoError(RuntimeError):
    """The API, network or local input prevented completion."""


class TripoTimeout(TripoError):
    """The task is still running after the local wait budget expired."""


def base_url() -> str:
    return os.environ.get("TRIPO_BASE_URL", DEFAULT_BASE_URL).rstrip("/")


def api_key() -> str:
    key = os.environ.get("TRIPO_API_KEY", "").strip()
    if not key:
        raise TripoError(
            "TRIPO_API_KEY is not set. Create a key at "
            "https://developers.tripo3d.com/zh/keys and set it in this "
            "terminal only (never in game code or the repository)."
        )
    return key


def _read_json(path: Path, default):
    if not path.is_file():
        return default
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return default


def _write_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp = path.with_name(path.name + ".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    temp.replace(path)


def _error_detail(exc: urllib.error.HTTPError) -> str:
    try:
        raw = exc.read().decode("utf-8", "replace").strip()
    except OSError:
        raw = ""
    return f"HTTP {exc.code}" + (f": {raw[:1500]}" if raw else "")


def request_json(method: str, path: str, key: str, payload=None, timeout: float = 90.0):
    """Send an authenticated JSON request and return the decoded envelope."""
    url = base_url() + path
    headers = {"Authorization": f"Bearer {key}", "Accept": "application/json"}
    data = None
    if payload is not None:
        data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = response.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as exc:
        raise TripoError(f"{method} {path} failed: {_error_detail(exc)}") from exc
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        raise TripoError(f"{method} {path} network error: {exc}") from exc
    try:
        decoded = json.loads(body)
    except ValueError as exc:
        raise TripoError(f"{method} {path} returned non-JSON: {body[:500]!r}") from exc
    if not isinstance(decoded, dict):
        raise TripoError(f"{method} {path} returned unexpected JSON: {body[:500]!r}")
    code = decoded.get("code", 0)
    if code not in (0, None):
        message = decoded.get("message") or decoded.get("msg") or decoded
        raise TripoError(f"{method} {path} rejected (code={code}): {message}")
    return decoded


def upload_image(path: Path, key: str) -> str:
    """POST /files as multipart/form-data and return the resulting file_token."""
    suffix = path.suffix.lower()
    if suffix not in IMAGE_MIME:
        raise TripoError(f"Unsupported image type {suffix!r}; use PNG, JPEG or WebP.")
    size = path.stat().st_size
    if size <= 0 or size > MAX_IMAGE_BYTES:
        raise TripoError(f"Image must be 1 byte .. 20 MB, got {size} bytes: {path}")

    boundary = "----tripo" + uuid.uuid4().hex
    # Header values must stay ASCII; the actual bytes are sent unchanged.
    filename = "".join(c if 32 <= ord(c) < 127 and c not in '"\\' else "_" for c in path.name)
    prefix = (
        f"--{boundary}\r\n"
        f'Content-Disposition: form-data; name="file"; filename="{filename}"\r\n'
        f"Content-Type: {IMAGE_MIME[suffix]}\r\n\r\n"
    ).encode("ascii")
    body = prefix + path.read_bytes() + f"\r\n--{boundary}--\r\n".encode("ascii")
    request = urllib.request.Request(
        base_url() + "/files",
        data=body,
        method="POST",
        headers={
            "Authorization": f"Bearer {key}",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "Accept": "application/json",
            "Content-Length": str(len(body)),
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            raw = response.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as exc:
        raise TripoError(f"POST /files failed: {_error_detail(exc)}") from exc
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        raise TripoError(f"POST /files network error: {exc}") from exc
    try:
        decoded = json.loads(raw)
    except ValueError as exc:
        raise TripoError(f"POST /files returned non-JSON: {raw[:500]!r}") from exc
    if decoded.get("code", 0) != 0:
        raise TripoError(f"POST /files rejected: {decoded}")
    token = (decoded.get("data") or {}).get("file_token")
    if not token:
        raise TripoError(f"POST /files returned no file_token: {decoded}")
    return token


def build_payload(args: argparse.Namespace) -> dict:
    """Translate CLI options into the documented v3 generation request body."""
    payload = {"model": args.model}
    geometry_only = bool(args.geometry_only or args.generate_parts)

    if geometry_only:
        if args.texture_quality or args.texture_version or args.no_pbr:
            raise TripoError(
                "--geometry-only/--generate-parts cannot be combined with "
                "--texture-quality, --texture-version or --no-pbr."
            )
        payload["texture"] = False
        payload["pbr"] = False
    elif args.no_pbr:
        # pbr=true (the server default) forces texture=true; pbr=false keeps
        # the generated base-colour texture but skips metal/roughness/normal.
        payload["pbr"] = False

    if args.geometry_quality:
        payload["geometry_quality"] = args.geometry_quality
    if args.face_limit is not None:
        if args.face_limit <= 0:
            raise TripoError("--face-limit must be a positive integer.")
        payload["face_limit"] = args.face_limit
    if args.texture_quality:
        payload["texture_quality"] = args.texture_quality
    if args.texture_version:
        payload["texture_version"] = args.texture_version
    if args.generate_parts:
        payload["generate_parts"] = True
    if args.smart_low_poly:
        payload["smart_low_poly"] = True
    if args.auto_size:
        payload["auto_size"] = True
    if args.model_seed is not None:
        payload["model_seed"] = args.model_seed
    return payload


def is_http_url(value: str) -> bool:
    parsed = urllib.parse.urlparse(value)
    return parsed.scheme in ("http", "https") and bool(parsed.netloc)


def wait_for_model(task_id: str, key: str, args: argparse.Namespace, record: dict, meta_path: Path):
    """Poll GET /tasks/{id} until success/failure and return (task, model_url)."""
    started = time.monotonic()
    quoted = urllib.parse.quote(task_id, safe="")
    last = None
    while True:
        envelope = request_json("GET", f"/tasks/{quoted}", key)
        task = envelope.get("data") or {}
        status = str(task.get("status", "unknown"))
        progress = task.get("progress")
        marker = (status, progress)
        if marker != last and (status != "running" or progress is None or int(progress) % 10 == 0 or int(progress) >= 95):
            stamp = time.strftime("%H:%M:%S")
            print(f"[{stamp}] {task_id} {status} {progress if progress is not None else '-'}%", flush=True)
            last = marker
        record["last_task"] = task
        record["updated_at"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
        _write_json(meta_path, record)

        if task.get("files_expired") is True:
            raise TripoError(
                f"Task {task_id} output has expired and was deleted by Tripo. "
                "Use a local backup or submit a new task. " + str(task.get("error_message") or "")
            )
        if status == "success":
            output = task.get("output") or {}
            url = output.get("model_url")
            if not isinstance(url, str) or not url:
                raise TripoError(
                    f"Task {task_id} succeeded but output.model_url is missing "
                    "(the files may have expired)."
                )
            return task, url
        if status in FAILED_STATUSES:
            detail = " ".join(
                str(x) for x in (task.get("error_code"), task.get("error_message")) if x
            )
            raise TripoError(f"Task {task_id} ended as {status}. {detail}".rstrip())
        if time.monotonic() - started >= args.timeout:
            raise TripoTimeout(
                f"Task {task_id} is still {status} after {args.timeout:g}s. "
                "It may still finish on Tripo's side; resume with:\n"
                f'  python tools/tripo_generate.py fetch --task-id {task_id} --out "{record["output_path"]}"'
            )
        time.sleep(args.interval)


def download_model(url: str, destination: Path) -> int:
    """Download a signed model URL. Deliberately sends no API key."""
    if not is_http_url(url):
        raise TripoError(f"Refusing non-HTTP model URL: {url!r}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_name(destination.name + ".part")
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(request, timeout=180) as response, open(partial, "wb") as handle:
            shutil.copyfileobj(response, handle)
        if partial.stat().st_size == 0:
            raise TripoError("Downloaded model file is empty.")
        os.replace(partial, destination)
        return destination.stat().st_size
    except TripoError:
        try:
            partial.unlink(missing_ok=True)
        except OSError:
            pass
        raise
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        try:
            partial.unlink(missing_ok=True)
        except OSError:
            pass
        raise TripoError(f"Model download failed: {exc}") from exc


def output_path(args: argparse.Namespace, default_stem: str) -> Path:
    if args.out:
        path = Path(args.out).expanduser()
    else:
        path = RAW_DIR / f"{default_stem}.glb"
    if path.suffix.lower() != ".glb":
        raise TripoError("Default H/P-series output is GLB; use a .glb --out path.")
    if path.exists() and not args.force:
        raise TripoError(f"Output already exists (pass --force to replace): {path}")
    path.parent.mkdir(parents=True, exist_ok=True)
    return path.resolve()


def finish(task_id: str, out: Path, meta_path: Path, record: dict, task: dict, url: str) -> None:
    record["output"] = task.get("output")
    record["files_expired"] = task.get("files_expired")
    record["files_expire_at"] = task.get("files_expire_at")
    record["credits_consumed"] = task.get("credits_consumed")
    _write_json(meta_path, record)
    print("Downloading output.model_url (signed URL, no Authorization header)...", flush=True)
    size = download_model(url, out)
    record["downloaded_bytes"] = size
    record["downloaded_at"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
    _write_json(meta_path, record)
    print(f"Saved raw GLB: {out} ({size} bytes)")
    if meta_path != out.with_name(out.name + ".task.json"):
        _write_json(out.with_name(out.name + ".task.json"), record)
    credits = task.get("credits_consumed")
    expire = task.get("files_expire_at")
    print("Task metadata:", out.with_name(out.name + ".task.json"))
    if credits is not None:
        print(f"Credits consumed: {credits}")
    if expire:
        print(f"Tripo files expire at: {expire} (local download is now your backup)")
    print("Next step: pixelize locally before adding to assets/ and scenes/ (README.md).")


def create(args: argparse.Namespace) -> int:
    key = api_key()
    if args.interval <= 0 or args.timeout <= 0:
        raise TripoError("--interval and --timeout must be greater than zero.")
    payload = build_payload(args)
    if args.command == "text":
        prompt = args.prompt.strip()
        if not prompt:
            raise TripoError("--prompt must not be empty.")
        if len(prompt) > 1024:
            raise TripoError("--prompt exceeds Tripo's 1024-character limit.")
        payload["prompt"] = prompt
        endpoint = "/generation/text-to-model"
        default_stem = "text_" + time.strftime("%Y%m%d_%H%M%S")
    else:
        source = args.image
        if is_http_url(source):
            payload["input"] = source
            default_stem = "image_url_" + time.strftime("%Y%m%d_%H%M%S")
        else:
            image_path = Path(source).expanduser()
            if not image_path.is_file():
                raise TripoError(f"--image must be a local file or http(s) URL, not found: {source}")
            print(f"Uploading reference image to /files: {image_path} ({image_path.stat().st_size} bytes)")
            payload["input"] = upload_image(image_path, key)
            safe_stem = "".join(c if c.isalnum() or c in "-_" else "_" for c in image_path.stem)[:40] or "image"
            default_stem = f"{safe_stem}_{time.strftime('%Y%m%d_%H%M%S')}"
        endpoint = "/generation/image-to-model"

    out = output_path(args, default_stem)
    meta_path = out.with_name(out.name + ".task.json")
    print(f"POST {base_url()}{endpoint}")
    envelope = request_json("POST", endpoint, key, payload)
    data = envelope.get("data") or {}
    task_id = data.get("task_id")
    if not task_id:
        raise TripoError(f"Create response has no data.task_id: {envelope}")
    print(f"Task created: {task_id}")
    record = {
        "task_id": task_id,
        "kind": args.command,
        "request": payload,
        "create_response": envelope,
        "created_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "output_path": str(out),
    }
    _write_json(meta_path, record)
    task, url = wait_for_model(task_id, key, args, record, meta_path)
    finish(task_id, out, meta_path, record, task, url)
    return 0


def fetch(args: argparse.Namespace) -> int:
    key = api_key()
    if args.interval <= 0 or args.timeout <= 0:
        raise TripoError("--interval and --timeout must be greater than zero.")
    task_id = args.task_id.strip()
    if not task_id:
        raise TripoError("--task-id must not be empty.")
    safe = "".join(c if c.isalnum() or c in "-_." else "_" for c in task_id)
    out = output_path(args, f"{safe}")
    meta_path = out.with_name(out.name + ".task.json")
    record = _read_json(meta_path, {})
    record.update({"task_id": task_id, "output_path": str(out)})
    task, url = wait_for_model(task_id, key, args, record, meta_path)
    finish(task_id, out, meta_path, record, task, url)
    return 0


def add_common(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--out", help="Destination .glb (default: tools_out/tripo_raw/<auto name>.glb).")
    parser.add_argument("--model", default=DEFAULT_MODEL, help=f"AI model version, required by Tripo (default: {DEFAULT_MODEL}).")
    parser.add_argument("--face-limit", type=int, help="Maximum output faces. Tripo suggests >=20,000 for H-series; smart_low_poly allows 500-20,000 triangles.")
    parser.add_argument("--geometry-quality", choices=("standard", "detailed"), help="H3.5/H3.1 geometry tier; detailed costs more credits.")
    parser.add_argument("--texture-quality", choices=("fast", "standard", "detailed", "extreme"), help="Texture tier; extreme is 8K and costs extra.")
    parser.add_argument("--texture-version", choices=("v3.5-20260815", "S-v1.0-20261209", "v3.0-20250812"), help="Pin the texture model independently.")
    parser.add_argument("--geometry-only", action="store_true", help="Send texture=false and pbr=false (cheapest H3.5 tier; raw geometry only).")
    parser.add_argument("--no-pbr", action="store_true", help="Keep base-colour texture but disable PBR maps (pbr=false).")
    parser.add_argument("--generate-parts", action="store_true", help="Ask for separated editable parts; implies geometry-only (texture=false, pbr=false).")
    parser.add_argument("--smart-low-poly", action="store_true", help="Clean low-poly topology; only v3.1-20260211 / v3.0-20250812.")
    parser.add_argument("--auto-size", action="store_true", help="Output real-world metre scale (auto_size=true).")
    parser.add_argument("--model-seed", type=int, help="Geometry seed for reproducible generations.")
    parser.add_argument("--interval", type=float, default=2.0, help="Polling interval in seconds (default: 2).")
    parser.add_argument("--timeout", type=float, default=600.0, help="Maximum local wait in seconds (default: 600).")
    parser.add_argument("--force", action="store_true", help="Allow replacing an existing output file.")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Download raw Tripo v3 GLB models into tools_out/tripo_raw using TRIPO_API_KEY.",
        epilog="Tripo generation is billed in credits; keep the raw download as backup because server files expire after 7 days.",
    )
    commands = parser.add_subparsers(dest="command", required=True)

    text = commands.add_parser("text", help="Text-to-model: POST /v3/generation/text-to-model.")
    add_common(text)
    text.add_argument("--prompt", required=True, help="What to model (<=1024 chars): shape, material, style, proportions.")
    text.set_defaults(handler=create)

    image = commands.add_parser("image", help="Image-to-model: optional POST /v3/files, then POST /v3/generation/image-to-model.")
    add_common(image)
    image.add_argument("--image", required=True, help="Local PNG/JPEG/WebP (<=20 MB) or a public http(s) image URL.")
    image.set_defaults(handler=create)

    fetch_cmd = commands.add_parser("fetch", help="Resume polling an existing task_id and download its GLB.")
    add_common(fetch_cmd)
    fetch_cmd.add_argument("--task-id", required=True, help="Task ID returned by a previous create request.")
    fetch_cmd.set_defaults(handler=fetch)
    return parser


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    try:
        return args.handler(args)
    except TripoTimeout as exc:
        print(f"TIMEOUT: {exc}", file=sys.stderr)
        return 2
    except TripoError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\nInterrupted. The task keeps running on Tripo; check its .task.json for task_id and use fetch.", file=sys.stderr)
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
