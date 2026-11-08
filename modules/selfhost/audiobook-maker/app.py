#!/usr/bin/env python3
"""audiobook-maker: EPUB -> audiobook through Kokoro, straight into the library.

The pipeline is deliberately small and dependency-light: an EPUB is read with
zipfile, its reading order comes from the OPF spine, chapters are turned into
audio by POSTing chapter-sized text to Kokoro's OpenAI-compatible
/v1/audio/speech endpoint, and the pieces are muxed into .m4b parts by ffmpeg.
Finished books are copied into `{Author}/{Series}/Vol N - Title/` inside the
Audiobookshelf library folder, which is exactly the layout ABS derives series
and sequence from when it creates the item.

Kokoro itself chunks text (target 175-250 tokens, absolute max 450), so one
request per chapter is fine; chapters are only cut into smaller segments so the
progress bar moves on very long chapters.
"""

from __future__ import annotations

import argparse
import json
import os
import queue
import re
import shutil
import subprocess
import threading
import time
import uuid
import zipfile
from contextlib import asynccontextmanager
from html.parser import HTMLParser
from pathlib import Path

import httpx
from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse, JSONResponse

KOKORO_URL = os.environ.get("KOKORO_URL", "http://127.0.0.1:8880").rstrip("/")
LIBRARY_ROOT = Path(os.environ.get("LIBRARY_ROOT", "/mnt/media/audiobooks"))
STATE_DIR = Path(os.environ.get("STATE_DIR", "/var/lib/audiobook-maker"))
FFMPEG = os.environ.get("FFMPEG", "ffmpeg")
FFPROBE = os.environ.get("FFPROBE", "ffprobe")
# The read-along mode shells out to a local spantrack checkout (see its README):
# it synthesizes one sentence at a time and writes the SMIL offsets itself, so
# the highlight cannot drift. Its virtualenv is user state, not a Nix package.
SPANTRACK_BIN = os.environ.get(
    "SPANTRACK_BIN", "/home/nir/Downloads/audiobook/spantrack/.venv/bin/spantrack"
)
DEFAULT_VOICE = os.environ.get("DEFAULT_VOICE", "af_heart")
SEGMENT_CHARS = int(os.environ.get("SEGMENT_CHARS", "4000"))
CHARS_PER_SECOND = 14.0  # rough Kokoro speaking rate, used for estimates only
APP_DIR = Path(__file__).resolve().parent

DRAFTS_DIR = STATE_DIR / "drafts"
JOBS_DIR = STATE_DIR / "jobs"
# Job records live outside the job work dir: a work dir is disposable (a narrated
# run leaves several GB of sentence cache in there), while the card and its
# download link must survive that deletion.
RECORDS_DIR = STATE_DIR / "records"
# Finished files worth keeping live here, so a narrated EPUB survives both a
# restart and the deletion of its (large, disposable) job work dir.
FILES_DIR = STATE_DIR / "files"

# ── text extraction ────────────────────────────────────────────────────────


class TextExtractor(HTMLParser):
    """Pull readable text out of an EPUB content document.

    Block-level tags become paragraph breaks; script/style/head content and
    inline markup are dropped. The first heading is kept as the chapter title.
    """

    BLOCKS = {
        "p",
        "div",
        "br",
        "li",
        "tr",
        "section",
        "article",
        "blockquote",
        "pre",
    }
    HEADINGS = {"h1", "h2", "h3", "h4"}

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []
        self.heading: str | None = None
        self._skip = 0
        self._heading_depth = 0
        self._heading_parts: list[str] = []
        self._title = ""
        self._in_title = 0

    def handle_starttag(self, tag, attrs):
        if tag in {"script", "style", "head"}:
            self._skip += 1
        elif tag == "title":
            self._in_title += 1
        elif tag in self.HEADINGS and self.heading is None:
            self._heading_depth += 1
        elif tag in self.BLOCKS:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in {"script", "style", "head"} and self._skip:
            self._skip -= 1
        elif tag == "title" and self._in_title:
            self._in_title -= 1
        elif tag in self.HEADINGS and self._heading_depth:
            self._heading_depth -= 1
            if self.heading is None:
                self.heading = " ".join("".join(self._heading_parts).split())
        elif tag in self.BLOCKS:
            self.parts.append("\n")

    def handle_data(self, data):
        if self._skip:
            return
        if self._in_title:
            self._title += data
            return
        if self._heading_depth and self.heading is None:
            self._heading_parts.append(data)
        self.parts.append(data)

    @property
    def text(self) -> str:
        raw = "".join(self.parts).replace("\u00a0", " ")
        lines = [re.sub(r"[ \t]+", " ", ln).strip() for ln in raw.split("\n")]
        return "\n".join(ln for ln in lines if ln)

    @property
    def title(self) -> str | None:
        return self.heading or self._title.strip() or None


def _parse_doc(data: bytes) -> TextExtractor:
    parser = TextExtractor()
    parser.feed(data.decode("utf-8", "replace"))
    return parser


WHITESPACE = re.compile(r"\s+")


def _label(html: str) -> str:
    return WHITESPACE.sub(" ", re.sub(r"<[^>]+>", "", html)).strip()


class Book:
    """A parsed EPUB: ordered chapters, optional cover, and OPF metadata."""

    def __init__(self, path: Path) -> None:
        self.path = path
        with zipfile.ZipFile(path) as zf:
            self.names = zf.namelist()
            self.opf_path = self._find_opf()
            opf_dir = self.opf_path.rsplit("/", 1)[0] if "/" in self.opf_path else ""
            self.opf = zf.read(self.opf_path).decode("utf-8", "replace")
            self.manifest = self._manifest()
            self.title, self.author, self.series, self.sequence, self.description = (
                self._metadata()
            )
            self.toc = self._toc(opf_dir)
            self.chapters = self._chapters(zf, opf_dir)
            self.cover_bytes = self._cover(zf, opf_dir)

    # -- archive layout
    def _find_opf(self) -> str:
        try:
            with zipfile.ZipFile(self.path) as zf:
                container = zf.read("META-INF/container.xml").decode("utf-8", "replace")
            match = re.search(r'full-path="([^"]+)"', container)
            if match:
                return match.group(1)
        except KeyError:
            pass
        opfs = [n for n in self.names if n.lower().endswith(".opf")]
        if not opfs:
            raise ValueError("not an EPUB: no OPF package document")
        return opfs[0]

    def _manifest(self) -> dict[str, dict[str, str]]:
        items: dict[str, dict[str, str]] = {}
        for tag in re.findall(r"<item\b[^>]*/?>", self.opf):
            ident = re.search(r'id="([^"]+)"', tag)
            href = re.search(r'href="([^"]+)"', tag)
            if ident and href:
                items[ident.group(1)] = {
                    "href": href.group(1),
                    "type": (re.search(r'media-type="([^"]+)"', tag) or [None, ""])[1],
                    "props": (re.search(r'properties="([^"]+)"', tag) or [None, ""])[1],
                }
        return items

    def _metadata(self):
        def first(pattern: str) -> str:
            match = re.search(pattern, self.opf, re.S)
            return _label(match.group(1)) if match else ""

        title = first(r"<dc:title[^>]*>(.*?)</dc:title>")
        author = first(r"<dc:creator[^>]*>(.*?)</dc:creator>")
        series = first(r"<meta[^>]+name=\"calibre:series\"[^>]+content=\"([^\"]*)\"")
        if not series:
            series = first(r"<meta[^>]+property=\"belongs-to-collection\"[^>]*>(.*?)<")
        sequence = first(r"<meta[^>]+name=\"calibre:series_index\"[^>]+content=\"([^\"]*)\"")
        description = first(r"<dc:description[^>]*>(.*?)</dc:description>")
        if "{series}" in series:  # some fan translations ship a placeholder
            series = ""
        sequence = sequence.split(".")[0].strip() if sequence else ""
        if sequence in {"0", ""}:
            sequence = ""
        return title, author, series, sequence, description

    def _toc(self, opf_dir: str) -> dict[str, str]:
        """href (archive-relative, no fragment) -> chapter label."""
        labels: dict[str, str] = {}
        candidates = [
            name
            for name in self.names
            if name.lower().endswith((".xhtml", ".html", ".ncx", ".htm"))
        ]
        with zipfile.ZipFile(self.path) as zf:
            for name in candidates:
                try:
                    data = zf.read(name).decode("utf-8", "replace")
                except Exception:
                    continue
                if "<navPoint" in data:  # EPUB 2 NCX
                    for point in re.findall(r"<navPoint\b.*?</navPoint>", data, re.S):
                        src = re.search(r'src="([^"#]+)', point)
                        label = re.search(r"<text[^>]*>(.*?)</text>", point, re.S)
                        if src and label:
                            labels.setdefault(
                                src.group(1), _label(label.group(1))
                            )
                if "<nav" in data and ("toc" in data or "epub:type" in data):
                    for link in re.findall(r"<a\b[^>]*href=\"([^\"#]+)[^\"]*\"[^>]*>(.*?)</a>", data, re.S):
                        labels.setdefault(link[0], _label(link[1]))
        base = opf_dir + "/" if opf_dir else ""
        return {k: v for k, v in labels.items() if v}

    def _resolve(self, opf_dir: str, href: str) -> str:
        clean = href.split("#")[0]
        return os.path.normpath(os.path.join(opf_dir, clean)) if opf_dir else clean

    def _chapters(self, zf: zipfile.ZipFile, opf_dir: str) -> list[dict]:
        spine = [
            m.group(1)
            for m in re.finditer(r'<itemref[^>]*idref="([^"]+)"', self.opf)
        ]
        chapters: list[dict] = []
        for ident in spine:
            item = self.manifest.get(ident)
            if not item or item["type"] not in {"application/xhtml+xml", "text/html", ""}:
                continue
            name = self._resolve(opf_dir, item["href"])
            if name not in self.names:
                continue
            try:
                parser = _parse_doc(zf.read(name))
            except Exception:
                continue
            text = parser.text
            label = self.toc.get(item["href"]) or self.toc.get(
                os.path.basename(item["href"])
            )
            if len(text) < 400 and chapters:
                # Front matter, part dividers and stray pages: keep the text,
                # but do not open a new chapter for it.
                chapters[-1]["text"] += "\n\n" + text if text else ""
                continue
            if not text:
                continue
            chapters.append(
                {
                    "title": label or parser.title or f"Chapter {len(chapters) + 1}",
                    "text": text,
                }
            )
        if not chapters:
            raise ValueError("no readable chapters found in EPUB")
        return chapters

    def _cover(self, zf: zipfile.ZipFile, opf_dir: str) -> bytes | None:
        ids = [
            m.group(1)
            for m in re.finditer(
                r'<meta[^>]+name="cover"[^>]+content="([^"]+)"', self.opf
            )
        ]
        for ident, item in self.manifest.items():
            if "cover-image" in (item["props"] or ""):
                ids.append(ident)
        for ident in ids:
            item = self.manifest.get(ident)
            if not item:
                continue
            name = self._resolve(opf_dir, item["href"])
            if name in self.names:
                try:
                    return zf.read(name)
                except Exception:
                    pass
        images = [
            n
            for n in self.names
            if n.lower().endswith((".jpg", ".jpeg", ".png"))
            and "cover" in os.path.basename(n).lower()
        ]
        if images:
            try:
                return zf.read(sorted(images, key=len)[0])
            except Exception:
                pass
        return None


def split_into_segments(text: str) -> list[str]:
    """Paragraph-preserving split so each Kokoro request stays modest."""
    paragraphs = [p for p in text.split("\n") if p.strip()]
    segments: list[str] = []
    current = ""
    for paragraph in paragraphs:
        while len(paragraph) > SEGMENT_CHARS:
            head, paragraph = paragraph[:SEGMENT_CHARS], paragraph[SEGMENT_CHARS:]
            if current:
                segments.append(current)
                current = ""
            segments.append(head)
        if len(current) + len(paragraph) + 1 > SEGMENT_CHARS and current:
            segments.append(current)
            current = paragraph
        else:
            current = f"{current}\n{paragraph}".strip()
    if current:
        segments.append(current)
    return segments


# ── audio pipeline ─────────────────────────────────────────────────────────


def _run(cmd: list[str]) -> None:
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode:
        tail = (proc.stderr or proc.stdout or "").strip().splitlines()[-6:]
        raise RuntimeError(f"{Path(cmd[0]).name} failed: " + " / ".join(tail))


def duration_of(path: Path) -> float:
    proc = subprocess.run(
        [
            FFPROBE,
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "default=nw=1:nk=1",
            str(path),
        ],
        capture_output=True,
        text=True,
    )
    try:
        return float(proc.stdout.strip())
    except ValueError:
        return 0.0


def synthesize(text: str, out: Path, voice: str, speed: float) -> None:
    payload = {
        "model": "kokoro",
        "input": text,
        "voice": voice,
        "speed": float(speed),
        "response_format": "aac",
        "stream": False,
    }
    last_error = ""
    for attempt in range(3):
        try:
            with httpx.Client(
                timeout=httpx.Timeout(connect=15.0, read=3600.0, write=120.0, pool=15.0)
            ) as client:
                response = client.post(f"{KOKORO_URL}/v1/audio/speech", json=payload)
            if response.status_code >= 400:
                last_error = f"HTTP {response.status_code}: {response.text[:300]}"
            elif not response.content:
                last_error = "empty response"
            else:
                out.write_bytes(response.content)
                return
        except Exception as error:  # network, timeout, connection reset
            last_error = f"{type(error).__name__}: {error}"
        time.sleep(3 * (attempt + 1))
    raise RuntimeError(f"Kokoro synthesis failed: {last_error}")


def concat(paths: list[Path], out: Path, work: Path) -> None:
    listing = work / f"concat-{uuid.uuid4().hex[:8]}.txt"
    listing.write_text(
        "".join(f"file '{p.as_posix()}'\n" for p in paths), encoding="utf-8"
    )
    _run(
        [
            FFMPEG,
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "concat",
            "-safe",
            "0",
            "-i",
            str(listing),
            "-c",
            "copy",
            str(out),
        ]
    )
    listing.unlink(missing_ok=True)


def meta_value(value: str) -> str:
    """ffmetadata is line- and `=`-delimited, so values must not carry those."""
    return re.sub(r"[=;\\\r\n]+", " ", str(value)).strip()


def write_ffmetadata(
    chapters: list[tuple[str, float]], tags: dict[str, str], path: Path
) -> None:
    lines = [";FFMETADATA1"]
    for key, value in tags.items():
        if value:
            lines.append(f"{key}={meta_value(value)}")
    start = 0.0
    for index, (title, length) in enumerate(chapters, start=1):
        end = start + length
        lines += [
            "[CHAPTER]",
            "TIMEBASE=1/1000",
            f"START={int(start * 1000)}",
            f"END={int(end * 1000)}",
            f"title={meta_value(f'{index:02d} - {title}')}",
        ]
        start = end
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def mux_part(
    chapter_files: list[Path],
    chapter_titles: list[str],
    out: Path,
    work: Path,
    tags: dict[str, str],
    cover: Path | None,
) -> None:
    lengths = [duration_of(path) for path in chapter_files]
    listing = work / f"part-{uuid.uuid4().hex[:8]}.txt"
    listing.write_text(
        "".join(f"file '{p.as_posix()}'\n" for p in chapter_files), encoding="utf-8"
    )
    meta = work / f"meta-{uuid.uuid4().hex[:8]}.txt"
    write_ffmetadata(list(zip(chapter_titles, lengths)), tags, meta)

    base = [
        FFMPEG,
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-f",
        "concat",
        "-safe",
        "0",
        "-i",
        str(listing),
        "-i",
        str(meta),
    ]
    if cover:
        base += ["-i", str(cover)]
    # Input options must follow every input, so the map flags come last.
    base += ["-map_metadata", "1", "-map", "0:a"]
    if cover:
        base += ["-map", "2:v", "-c:v", "mjpeg", "-disposition:v", "attached_pic"]
    faststart = ["-movflags", "+faststart", str(out)]

    try:
        # Kokoro returns ADTS AAC; the mp4 muxer converts it in place, so the
        # common path is a straight copy with no re-encode.
        _run(base + ["-c:a", "copy"] + faststart)
    except RuntimeError:
        _run(base + ["-c:a", "aac", "-b:a", "64k"] + faststart)
    listing.unlink(missing_ok=True)
    meta.unlink(missing_ok=True)


def target_folder(job: dict) -> Path:
    author = job["author"] or "Unknown Author"
    title = job["title"]
    if job["series"]:
        sequence = job["sequence"] or "1"
        book = f"Vol {sequence} - {title}"
        return LIBRARY_ROOT / author / job["series"] / book
    return LIBRARY_ROOT / author / title


def cover_to_jpg(raw: bytes | None, work: Path) -> Path | None:
    if not raw:
        return None
    # The raw image may be jpg, png or webp; ffmpeg sniffs the content, so the
    # extension only has to stop it guessing.
    source = work / "cover.src"
    source.write_bytes(raw)
    out = work / "cover.jpg"
    try:
        _run(
            [
                FFMPEG,
                "-y",
                "-hide_banner",
                "-loglevel",
                "error",
                "-i",
                str(source),
                "-vf",
                "scale=trunc(iw/2)*2:trunc(ih/2)*2",
                str(out),
            ]
        )
        return out
    except RuntimeError:
        return None


def run_job(job: dict, update) -> None:
    if job.get("mode") == "narrated":
        run_narrated_job(job, update)
    else:
        run_m4b_job(job, update)


PROJECTION = re.compile(
    r"projected: (?P<chars>[\d,]+) characters, ~(?P<audio>[^,]+) audio"
)
NARRATED_DOC = re.compile(r"^narrated (?P<path>\S+)")
NARRATE_DOC = re.compile(r"^\s*narrate\s+(?P<path>\S+)")


def parse_clock(value: str) -> int | None:
    """Turn `6m 4s`, `1h 20m 3s` or `0:06:13.397` into seconds."""
    value = value.strip()
    if ":" in value:
        total = 0.0
        for part in value.split(":"):
            total = total * 60 + float(part)
        return int(total)
    match = re.match(r"(?:(?P<h>\d+)h)?\s*(?:(?P<m>\d+)m)?\s*(?:(?P<s>\d+)s)?", value)
    if not match or not any(match.groupdict().values()):
        return None
    return (
        int(match.group("h") or 0) * 3600
        + int(match.group("m") or 0) * 60
        + int(match.group("s") or 0)
    )


def run_streaming(cmd: list[str], job: dict, on_line) -> None:
    """Run `cmd`, stream each output line to `on_line`, and honour cancel."""
    process = subprocess.Popen(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
        # spantrack looks `ffmpeg` up on PATH, and systemd's PATH has no Nix
        # store entries, so hand it the directory holding our own ffmpeg.
        env={**os.environ, "PATH": os.pathsep.join(
            [str(Path(FFMPEG).parent), os.environ.get("PATH", "")]
        )},
    )
    assert process.stdout is not None
    try:
        for line in process.stdout:
            if job.get("cancel"):
                process.terminate()
                raise KeyboardInterrupt
            on_line(line.rstrip("\n"))
    finally:
        process.stdout.close()
        code = process.wait()
    if code:
        raise RuntimeError(f"{Path(cmd[0]).name} exited with {code}")


def read_media_duration(epub: Path) -> int | None:
    """Total `media:duration` of the finished narrated EPUB, in seconds."""
    try:
        with zipfile.ZipFile(epub) as archive:
            opf = next(n for n in archive.namelist() if n.endswith(".opf"))
            document = archive.read(opf).decode("utf-8", "replace")
    except Exception:
        return None
    totals = re.findall(
        r'property="media:duration"(?:\s*/>|>([^<]*)<)', document
    )
    clocks = [clock for clock in (parse_clock(t) for t in totals if t) if clock]
    return max(clocks) if clocks else None


def run_narrated_job(job: dict, update) -> None:
    """Read-along mode: sentence-by-sentence narration with EPUB 3 Media Overlays."""
    if not os.access(SPANTRACK_BIN, os.X_OK):
        raise RuntimeError(
            f"spantrack is not executable at {SPANTRACK_BIN}; set SPANTRACK_BIN"
        )
    work = Path(job["work_dir"])
    work.mkdir(parents=True, exist_ok=True)
    # spantrack edits a working copy and keeps a content-addressed sentence
    # cache next to it, so a cancelled job resumes without re-synthesizing.
    source = work / "source.epub"
    if not source.exists():
        shutil.copyfile(job["_epub"], source)
    out_dir = work / "out"
    out_dir.mkdir(exist_ok=True)
    target = out_dir / f"{job['title']}.narrated.epub"
    cache = work / "spantrack"
    base = [
        SPANTRACK_BIN,
        str(source),
        "--tts-url",
        KOKORO_URL,
        "--voice",
        job["voice"],
        "--speed",
        str(job["speed"]),
        # `opus:32k` and friends. Opus at a low bitrate roughly halves the
        # EPUB, which matters for a 20 h book you want to pull on a phone.
        "--audio-format",
        job.get("audio_format", "mp3:64k").split(":", 1)[0],
        "--bitrate",
        job.get("audio_format", "mp3:64k").split(":", 1)[-1],
        "--work-dir",
        str(cache),
    ]

    # Pass 1: the narration set and the projection, which is what the progress
    # bar counts against. It does no synthesis and takes a second or two.
    documents: list[str] = []
    def dry_line(line: str) -> None:
        if match := NARRATE_DOC.match(line):
            documents.append(match.group("path"))
        elif match := PROJECTION.search(line):
            seconds = parse_clock(match.group("audio"))
            update(
                chapters_total=len(documents),
                chars=int(match.group("chars").replace(",", "")),
                est_seconds=seconds,
                message=f"spantrack will narrate {len(documents)} documents",
            )

    run_streaming(base + ["--dry-run"], job, dry_line)
    if not documents:
        raise RuntimeError("spantrack found nothing to narrate in this EPUB")
    log(job, f"narrated mode: {len(documents)} documents, cache {cache}")

    # Pass 2: the real run. Each `narrated <path>` line is one finished document.
    done = 0

    def run_line(line: str) -> None:
        nonlocal done
        if NARRATED_DOC.match(line):
            done += 1
            update(
                chapters_done=done,
                segments_done=done,
                message=f"narrated {done}/{len(documents)}: {line.split(' ', 1)[1]}",
            )
        elif line.strip():
            log(job, line)

    run_streaming(base + ["-o", str(target)], job, run_line)
    if not target.exists():
        raise RuntimeError("spantrack finished without writing an EPUB")

    FILES_DIR.mkdir(parents=True, exist_ok=True)
    published = FILES_DIR / target.name
    shutil.copyfile(target, published)

    update(
        status="running",
        segments_done=len(documents),
        chapters_done=len(documents),
        duration_seconds=read_media_duration(target),
        downloads=[{"index": 0, "name": target.name, "size": target.stat().st_size}],
        _artifacts=[str(published)],
        message=f"wrote {target.name}",
    )
    update(message="done - download the narrated EPUB")


def run_m4b_job(job: dict, update) -> None:
    work = Path(job["work_dir"])
    work.mkdir(parents=True, exist_ok=True)
    chapters = job["_chapters"]
    split = job["split"]
    cover = cover_to_jpg(job["_cover"], work)

    # ── chapters -> audio
    chapter_files: list[Path] = []
    chapter_titles: list[str] = []
    done = 0
    for index, chapter in enumerate(chapters):
        if job.get("cancel"):
            raise KeyboardInterrupt
        directory = work / f"ch{index + 1:04d}"
        directory.mkdir(exist_ok=True)
        segments = split_into_segments(chapter["text"])
        pieces: list[Path] = []
        for number, segment in enumerate(segments, start=1):
            piece = directory / f"seg{number:04d}.aac"
            if not piece.exists() or piece.stat().st_size == 0:
                synthesize(segment, piece, job["voice"], job["speed"])
            pieces.append(piece)
            done += 1
            update(
                segments_done=done,
                message=f"chapter {index + 1}/{len(chapters)}: {chapter['title']}",
            )
        chapter_audio = work / f"ch{index + 1:04d}.aac"
        if len(pieces) == 1:
            shutil.copyfile(pieces[0], chapter_audio)
        else:
            concat(pieces, chapter_audio, work)
        chapter_files.append(chapter_audio)
        chapter_titles.append(chapter["title"])
        update(
            chapters_done=index + 1,
            est_seconds=int(
                sum(duration_of(p) for p in chapter_files)
                or job["est_seconds"]
            ),
        )

    # ── audio -> .m4b parts
    out_dir = work / "out"
    out_dir.mkdir(exist_ok=True)
    groups = (
        [
            list(range(i, min(i + split, len(chapter_files))))
            for i in range(0, len(chapter_files), split)
        ]
        if split
        else [list(range(len(chapter_files)))]
    )
    produced: list[str] = []
    total = len(chapter_files)
    for part_number, group in enumerate(groups, start=1):
        if job.get("cancel"):
            raise KeyboardInterrupt
        suffix = f" - Part {part_number:02d}" if split else ""
        name = f"{job['title']}{suffix}.m4b"
        tags = {
            "title": f"{job['title']}{suffix}",
            "artist": job["author"],
            "album_artist": job["author"],
            "album": (
                f"{job['series']}"
                + (f" Vol {job['sequence']}" if job["series"] and job["sequence"] else "")
                + (f" - {job['title']}" if job["series"] else "")
            ),
            "genre": "Audiobook",
            "comment": "Narrated by Kokoro TTS",
            "composer": "Kokoro TTS",
        }
        if job["series"] and job["sequence"]:
            match = re.match(r"\d+", str(job["sequence"]))
            if match:
                tags["track"] = match.group(0)
        mux_part(
            [chapter_files[i] for i in group],
            [chapter_titles[i] for i in group],
            out_dir / name,
            work,
            tags,
            cover,
        )
        produced.append(name)
        update(
            message=f"wrote {name} ({len(group)}/{total} chapters)",
            files=produced,
        )

    # ── publish into the Audiobookshelf library
    if job.get("publish", True) is False:
        update(files=produced, message="pipeline finished (publish disabled)")
        return
    book_dir = target_folder(job)
    if job.get("cancel"):
        raise KeyboardInterrupt
    book_dir.mkdir(parents=True, exist_ok=True)
    for name in produced:
        shutil.copyfile(out_dir / name, book_dir / name)
    if cover:
        shutil.copyfile(cover, book_dir / "cover.jpg")
    (book_dir / "metadata.json").write_text(
        json.dumps(
            {
                "title": job["title"],
                "authors": [job["author"]] if job["author"] else [],
                "seriesName": job["series"] or None,
                "seriesSequence": job["sequence"] or None,
                "narrators": ["Kokoro TTS"],
                "description": job.get("description") or "",
                "publishedYear": None,
                "genres": ["Audiobook"],
            },
            indent=2,
        ),
        encoding="utf-8",
    )
    update(
        book_dir=str(book_dir),
        files=produced,
        duration_seconds=int(sum(duration_of(out_dir / n) for n in produced)),
        downloads=[
            {"index": index, "name": name, "size": (out_dir / name).stat().st_size}
            for index, name in enumerate(produced)
        ],
        _artifacts=[str(out_dir / name) for name in produced],
        message=f"published to {book_dir}",
    )


# ── job store ──────────────────────────────────────────────────────────────

JOBS: dict[str, dict] = {}
LOCK = threading.Lock()
QUEUE: "queue.Queue[str]" = queue.Queue()


def public(job: dict) -> dict:
    return {k: v for k, v in job.items() if not k.startswith("_") and k != "cancel"}


def save(job: dict) -> None:
    RECORDS_DIR.mkdir(parents=True, exist_ok=True)
    path = RECORDS_DIR / f"{job['id']}.json"
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(public(job), indent=2), encoding="utf-8")
    tmp.replace(path)


def update_job(job: dict, **fields) -> None:
    with LOCK:
        job.update(fields)
        job["updated"] = time.time()
        save(job)


def log(job: dict, message: str) -> None:
    print(f"[{job['id'][:8]}] {message}", flush=True)
    with LOCK:
        job.setdefault("log", []).append(f"{time.strftime('%H:%M:%S')} {message}")
        job["log"] = job["log"][-300:]
        save(job)


def worker() -> None:
    while True:
        job_id = QUEUE.get()
        job = JOBS.get(job_id)
        if not job or job.get("cancel"):
            continue
        log(job, f"start: {job['title']} ({job['chapters_total']} chapters, "
                 f"{job['segments_total']} segments, voice {job['voice']})")
        update_job(job, status="running", started=time.time())
        try:
            run_job(job, lambda **fields: update_job(job, **fields))
            update_job(
                job,
                status="done",
                message=(
                    "done - download the narrated EPUB"
                    if job.get("mode") == "narrated"
                    else "done - Audiobookshelf picks the book up from its watcher"
                ),
                finished=time.time(),
            )
            log(job, f"done in {int(time.time() - job['started'])}s")
        except KeyboardInterrupt:
            update_job(job, status="canceled", message="canceled", finished=time.time())
            log(job, "canceled")
        except Exception as error:
            update_job(
                job,
                status="error",
                error=f"{type(error).__name__}: {error}"[:1000],
                message="failed",
                finished=time.time(),
            )
            log(job, f"error: {type(error).__name__}: {error}")


def restore_jobs() -> None:
    DRAFTS_DIR.mkdir(parents=True, exist_ok=True)
    FILES_DIR.mkdir(parents=True, exist_ok=True)
    JOBS_DIR.mkdir(parents=True, exist_ok=True)
    RECORDS_DIR.mkdir(parents=True, exist_ok=True)
    for path in sorted(RECORDS_DIR.glob("*.json")):
        try:
            job = json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            continue
        if job.get("status") == "running":
            job["status"] = "error"
            job["error"] = "server restarted while this job was running"
        JOBS[job["id"]] = job
    threading.Thread(target=worker, daemon=True).start()


@asynccontextmanager
async def lifespan(_: FastAPI):
    restore_jobs()
    yield


app = FastAPI(title="audiobook-maker", lifespan=lifespan)


# ── HTTP API ───────────────────────────────────────────────────────────────


@app.get("/")
def index() -> FileResponse:
    return FileResponse(APP_DIR / "index.html")


@app.get("/api/health")
def health() -> dict:
    try:
        kokoro = httpx.get(f"{KOKORO_URL}/health", timeout=5).json()
    except Exception as error:
        kokoro = {"status": f"unreachable: {type(error).__name__}"}
    return {
        "kokoro": kokoro,
        "library": str(LIBRARY_ROOT),
        "queued": QUEUE.qsize(),
        "jobs": len(JOBS),
        "default_voice": DEFAULT_VOICE,
        "spantrack": {"path": SPANTRACK_BIN, "available": os.access(SPANTRACK_BIN, os.X_OK)},
    }


@app.get("/api/voices")
def voices() -> dict:
    try:
        data = httpx.get(f"{KOKORO_URL}/v1/audio/voices", timeout=15).json()
    except Exception as error:
        raise HTTPException(502, f"Kokoro unreachable: {error}")
    items = data.get("voices", data if isinstance(data, list) else [])
    return {
        "default": DEFAULT_VOICE,
        "voices": sorted(
            (v["name"] if isinstance(v, dict) else str(v)) for v in items
        ),
    }


@app.post("/api/inspect")
async def inspect(file: UploadFile = File(...)) -> JSONResponse:
    if not (file.filename or "").lower().endswith(".epub"):
        raise HTTPException(400, "expected an .epub file")
    draft_id = uuid.uuid4().hex
    directory = DRAFTS_DIR / draft_id
    directory.mkdir(parents=True, exist_ok=True)
    epub = directory / "book.epub"
    with epub.open("wb") as handle:
        while chunk := await file.read(1 << 20):
            handle.write(chunk)
    try:
        book = Book(epub)
    except Exception as error:
        shutil.rmtree(directory, ignore_errors=True)
        raise HTTPException(400, f"could not read EPUB: {error}")
    chars = sum(len(c["text"]) for c in book.chapters)
    payload = {
        "draftId": draft_id,
        "filename": file.filename,
        "title": book.title or epub.stem,
        "author": book.author,
        "series": book.series,
        "sequence": book.sequence,
        "description": book.description,
        "chapters": len(book.chapters),
        "chars": chars,
        "estMinutes": int(chars / CHARS_PER_SECOND / 60),
        "hasCover": book.cover_bytes is not None,
        "chapterTitles": [c["title"] for c in book.chapters][:200],
    }
    (directory / "draft.json").write_text(json.dumps(payload), encoding="utf-8")
    return JSONResponse(payload)


@app.get("/api/drafts/{draft_id}/cover")
def draft_cover(draft_id: str) -> FileResponse:
    directory = DRAFTS_DIR / re.sub(r"[^0-9a-f]", "", draft_id)
    epub = directory / "book.epub"
    if not epub.exists():
        raise HTTPException(404, "no such draft")
    work = directory / "cover.jpg"
    if not work.exists():
        raw = Book(epub).cover_bytes
        made = cover_to_jpg(raw, directory)
        if not made:
            raise HTTPException(404, "no cover in this EPUB")
        if made != work:
            shutil.move(made, work)
    return FileResponse(work)


@app.get("/api/jobs")
def list_jobs() -> dict:
    with LOCK:
        jobs = [public(job) for job in JOBS.values()]
    jobs.sort(key=lambda j: j.get("created", 0), reverse=True)
    return {"jobs": jobs}


@app.get("/api/jobs/{job_id}")
def get_job(job_id: str) -> dict:
    job = JOBS.get(job_id)
    if not job:
        raise HTTPException(404, "no such job")
    with LOCK:
        return public(job)


def artifact_candidates(job: dict, index: int) -> list[Path]:
    """Every place a produced file may live, best guess first.

    `_artifacts` is in-memory only, so a restarted server (or a card left over
    from an earlier run) falls back to the names recorded in `downloads`: the
    job's own out dir, then the persistent files dir, then - for m4b jobs - the
    copy already sitting in the Audiobookshelf library folder.
    """
    candidates: list[Path] = []
    artifacts = job.get("_artifacts") or []
    if 0 <= index < len(artifacts):
        candidates.append(Path(artifacts[index]))
    entries = job.get("downloads") or []
    if 0 <= index < len(entries):
        name = (entries[index] or {}).get("name") or ""
        if name:
            candidates.append(Path(job["work_dir"]) / "out" / name)
            candidates.append(FILES_DIR / name)
            if job.get("book_dir"):
                candidates.append(Path(job["book_dir"]) / name)
    return candidates


@app.get("/api/jobs/{job_id}/download")
def download_job_file(job_id: str, index: int = 0) -> FileResponse:
    """Hand back a produced file: .m4b parts or the narrated EPUB."""
    job = JOBS.get(job_id)
    if not job:
        raise HTTPException(404, "no such job")
    candidates = artifact_candidates(job, index)
    if not candidates:
        raise HTTPException(404, "this job has no downloadable file")
    for path in candidates:
        if path.exists():
            return FileResponse(path, filename=path.name)
    raise HTTPException(
        410,
        "the file is gone ("
        + ", ".join(str(path) for path in candidates)
        + "); job work dirs can be deleted once you have the book",
    )


@app.post("/api/jobs/{job_id}/cancel")
def cancel_job(job_id: str) -> dict:
    job = JOBS.get(job_id)
    if not job:
        raise HTTPException(404, "no such job")
    job["cancel"] = True
    if job["status"] == "queued":
        update_job(job, status="canceled", message="canceled")
    return {"ok": True}


@app.post("/api/jobs")
def create_job(
    draftId: str = Form(...),
    title: str = Form(...),
    author: str = Form(""),
    series: str = Form(""),
    sequence: str = Form(""),
    voice: str = Form(DEFAULT_VOICE),
    speed: float = Form(1.0),
    split: str = Form(""),
    mode: str = Form("m4b"),
    audioFormat: str = Form("mp3:64k"),
) -> dict:
    mode = "narrated" if mode == "narrated" else "m4b"
    audio_format = audioFormat if re.fullmatch(r"(mp3|opus):[0-9]+k", audioFormat) else "mp3:64k"
    if mode == "narrated" and not os.access(SPANTRACK_BIN, os.X_OK):
        raise HTTPException(500, f"spantrack is missing at {SPANTRACK_BIN}")
    directory = DRAFTS_DIR / re.sub(r"[^0-9a-f]", "", draftId)
    epub = directory / "book.epub"
    if not epub.exists():
        raise HTTPException(404, "draft not found - upload the EPUB again")
    draft = json.loads((directory / "draft.json").read_text(encoding="utf-8"))
    book = Book(epub)
    segments = sum(len(split_into_segments(c["text"])) for c in book.chapters)
    chars = sum(len(c["text"]) for c in book.chapters)
    if e := [j for j in JOBS.values() if j["status"] in {"queued", "running"}]:
        raise HTTPException(409, f"already working on {e[0]['title']}")

    job_id = uuid.uuid4().hex
    job_dir = JOBS_DIR / job_id
    job_dir.mkdir(parents=True, exist_ok=True)
    job = {
        "id": job_id,
        "created": time.time(),
        "updated": time.time(),
        "status": "queued",
        "filename": draft["filename"],
        "title": title.strip(),
        "author": author.strip(),
        "series": series.strip(),
        "sequence": sequence.strip(),
        "description": draft.get("description") or "",
        "voice": voice,
        "speed": float(speed),
        "mode": mode,
        "audio_format": audio_format,
        "split": int(split) if str(split).strip().isdigit() else None,
        "chapters_total": len(book.chapters),
        "segments_total": segments,
        "segments_done": 0,
        "chapters_done": 0,
        "chars": chars,
        "est_seconds": int(chars / CHARS_PER_SECOND),
        "duration_seconds": None,
        "message": "queued",
        "error": None,
        "files": [],
        "downloads": [],
        "book_dir": None,
        "log": [],
        "work_dir": str(job_dir),
        "_chapters": book.chapters,
        "_cover": book.cover_bytes,
        "_epub": str(epub),
    }
    JOBS[job_id] = job
    save(job)
    QUEUE.put(job_id)
    return public(job)


# ── CLI, for testing the pipeline without the web UI ───────────────────────


def main() -> None:
    parser = argparse.ArgumentParser(description="EPUB -> audiobook (CLI mode)")
    parser.add_argument("--epub", required=True)
    parser.add_argument("--out", default="/tmp/audiobook-maker")
    parser.add_argument("--title")
    parser.add_argument("--author", default="")
    parser.add_argument("--series", default="")
    parser.add_argument("--sequence", default="")
    parser.add_argument("--voice", default=DEFAULT_VOICE)
    parser.add_argument("--speed", type=float, default=1.0)
    parser.add_argument("--split", type=int, default=0)
    parser.add_argument("--limit-chapters", type=int, default=0)
    parser.add_argument("--no-publish", action="store_true")
    args = parser.parse_args()

    epub = Path(args.epub)
    book = Book(epub)
    chapters = book.chapters[: args.limit_chapters or len(book.chapters)]
    job = {
        "id": "cli-test",
        "publish": not args.no_publish,
        "title": args.title or book.title or epub.stem,
        "author": args.author or book.author,
        "series": args.series or book.series,
        "sequence": args.sequence or book.sequence,
        "description": book.description,
        "voice": args.voice,
        "speed": args.speed,
        "split": args.split or None,
        "chapters_total": len(chapters),
        "segments_total": sum(len(split_into_segments(c["text"])) for c in chapters),
        "segments_done": 0,
        "est_seconds": 0,
        "files": [],
        "work_dir": str(Path(args.out) / "work"),
        "_chapters": chapters,
        "_cover": book.cover_bytes,
        "status": "running",
    }
    Path(job["work_dir"]).mkdir(parents=True, exist_ok=True)

    def update(**fields):
        job.update(fields)
        print(
            f"  {job['segments_done']}/{job['segments_total']} segments"
            f" - {job.get('message', '')}",
            flush=True,
        )

    run_job(job, update)
    print(
        json.dumps(
            {
                "out_dir": str(Path(job["work_dir"]) / "out"),
                "book_dir": job.get("book_dir"),
                "files": job["files"],
            },
            indent=2,
        )
    )


if __name__ == "__main__":
    main()
