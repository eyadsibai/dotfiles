"""Shared helpers for the living-room tools (lgtv, samsungtv, dlna, cast).

Kept dependency-free (stdlib only) so both plain Python scripts (`dlna`, `cast`)
and `uv run --script` tools (`lgtv`, `samsungtv`) can import it directly.
"""
import contextlib
import json
import os
import re
import socket
import sys
from xml.sax.saxutils import escape

sys.dont_write_bytecode = True

DLNA_FLAGS = "01700000000000000000000000000000"
YT_ID_RE = re.compile(r"(?:v=|youtu\.be/|/shorts/|/embed/|/live/)([\w-]{11})")


def read_json(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {} if default is None else default


def write_json(path, data, indent=None):
    path = os.fspath(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=indent)
        if indent is not None:
            f.write("\n")
    os.replace(tmp, path)


def local_ip_for(host):
    """Outbound IPv4 address used to reach host (no packets sent on UDP connect)."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.connect((host, 9))
        return probe.getsockname()[0]


def wol_packet(mac):
    raw = re.sub(r"[^0-9a-fA-F]", "", mac or "")
    if len(raw) != 12:
        raise ValueError(f"invalid MAC address: {mac!r}")
    return b"\xff" * 6 + bytes.fromhex(raw) * 16


def send_wol(mac, host=""):
    """Broadcast a Wake-on-LAN magic packet to 255.255.255.255 and host's /24 broadcast."""
    packet = wol_packet(mac)
    targets = {"255.255.255.255"}
    if host and host.count(".") == 3:
        targets.add(host.rsplit(".", 1)[0] + ".255")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        for target in sorted(targets):
            for port in (9, 7):
                s.sendto(packet, (target, port))


def parse_youtube_id(s):
    m = YT_ID_RE.search(s or "")
    if m:
        return m.group(1)
    if re.fullmatch(r"[\w-]{11}", s or ""):
        return s
    raise ValueError(f"can't find a YouTube video id in {s!r}")


@contextlib.contextmanager
def raw_terminal():
    """Put stdin into raw mode and restore termios settings cleanly on exit."""
    import termios
    import tty

    if not sys.stdin.isatty():
        raise RuntimeError("remote needs a terminal")
    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    try:
        tty.setraw(fd)
        yield fd
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)
        print()


def truncate_utf8(text, max_bytes=110):
    """LG's DLNA player silently ignores items whose UTF-8 title exceeds ~128 bytes."""
    raw = (text or "").encode("utf-8")
    if len(raw) <= max_bytes:
        return text or ""
    return raw[: max_bytes - 3].decode("utf-8", errors="ignore").rstrip() + "…"


def didl_video_metadata(title, url, mime, subs_url=None, pinfo=None):
    safe_title = truncate_utf8(title)
    protocol = pinfo or f"http-get:*:{mime}:*"
    sub_res = (
        f'<res protocolInfo="http-get:*:text/srt:*">{escape(subs_url)}</res>'
        f'<sec:CaptionInfoEx sec:type="srt">{escape(subs_url)}</sec:CaptionInfoEx>'
    ) if subs_url else ""
    return (
        '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
        'xmlns:sec="http://www.sec.co.kr/">'
        f'<item id="0" parentID="-1" restricted="1"><dc:title>{escape(safe_title)}</dc:title>'
        '<upnp:class>object.item.videoItem</upnp:class>'
        f'<res protocolInfo="{protocol}">{escape(url)}</res>{sub_res}</item></DIDL-Lite>'
    )


def parse_byte_range(header, size):
    """Parse an HTTP Range header against file `size`.

    Returns `("full", 0, size - 1)` when no Range is requested,
    `("partial", start, end)` for a valid byte range, or `("invalid", 0, -1)` for 416.
    """
    m = re.match(r"bytes=(\d*)-(\d*)", header or "")
    if not (m and (m.group(1) or m.group(2))):
        return "full", 0, size - 1
    if size <= 0:
        return "invalid", 0, -1
    if m.group(1):
        start = int(m.group(1))
        end = int(m.group(2)) if m.group(2) else size - 1
    else:
        suffix = int(m.group(2))
        if suffix <= 0:
            return "invalid", 0, -1
        start = max(0, size - suffix)
        end = size - 1
    end = min(end, size - 1)
    if start >= size or start > end:
        return "invalid", 0, -1
    return "partial", start, end


def serve_bytes(handler, data, content_type, body=True):
    handler.send_response(200)
    handler.send_header("Content-Type", content_type)
    handler.send_header("Content-Length", str(len(data)))
    handler.end_headers()
    if body:
        try:
            handler.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError):
            pass


def serve_range_file(handler, path, mime, body=True, subs_url=None, op="01"):
    """Serve `path` with HTTP Range seeking and DLNA streaming/subtitle headers."""
    size = os.path.getsize(path)
    kind, start, end = parse_byte_range(handler.headers.get("Range"), size)
    if kind == "invalid":
        handler.send_error(416)
        return
    if kind == "partial":
        handler.send_response(206)
        handler.send_header("Content-Range", f"bytes {start}-{end}/{size}")
    else:
        handler.send_response(200)
    length = 0 if size == 0 else (end - start + 1)
    handler.send_header("Content-Type", mime)
    handler.send_header("Accept-Ranges", "bytes")
    handler.send_header("Content-Length", str(length))
    handler.send_header("transferMode.dlna.org", "Streaming")
    handler.send_header("contentFeatures.dlna.org", f"DLNA.ORG_OP={op};DLNA.ORG_FLAGS={DLNA_FLAGS}")
    if subs_url:
        handler.send_header("CaptionInfo.sec", subs_url)
    handler.end_headers()
    if not body or length == 0:
        return
    with open(path, "rb") as f:
        f.seek(start)
        left = length
        try:
            while left > 0:
                chunk = f.read(min(1 << 20, left))
                if not chunk:
                    break
                handler.wfile.write(chunk)
                left -= len(chunk)
        except (BrokenPipeError, ConnectionResetError):
            pass
