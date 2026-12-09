import os
import re
import uuid
import shutil
import tempfile
import subprocess
from typing import List, Optional

import httpx
import imageio_ffmpeg
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import yt_dlp

SUPABASE_URL = os.getenv("SUPABASE_URL", "https://sfykecfaynskpjaxcood.supabase.co").rstrip("/")
SUPABASE_KEY = os.getenv("SUPABASE_KEY", "sb_publishable_9mjKtk7or1jU_iLiW7Nj-g_bibg33pB")
BUCKET_NAME = "music"
MAX_TRACKS_LIMIT = 150

HEADERS = {
    "apikey": SUPABASE_KEY,
    "Authorization": f"Bearer {SUPABASE_KEY}",
}

app = FastAPI(title="Personal Cloud Music Backend")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


class SearchResult(BaseModel):
    video_id: str
    title: str
    artist: str
    duration_sec: int
    webpage_url: str


class AddTrackRequest(BaseModel):
    video_id: str
    title: str
    artist: str
    duration_sec: int
    webpage_url: str


def parse_title_and_artist(raw_title: str, uploader: Optional[str]) -> tuple[str, str]:
    cleaned = re.sub(r"\((Official.*?|Audio|Video|Lyrics?|HD|4K)\)", "", raw_title, flags=re.IGNORECASE)
    cleaned = re.sub(r"\[(Official.*?|Audio|Video|Lyrics?|HD|4K)\]", "", cleaned, flags=re.IGNORECASE).strip()
    if " - " in cleaned:
        parts = cleaned.split(" - ", 1)
        return parts[1].strip(), parts[0].strip()
    fallback_artist = (uploader or "Неизвестный исполнитель").replace(" - Topic", "").strip()
    return cleaned, fallback_artist


@app.get("/")
def healthcheck():
    return {"status": "ok", "service": "cloud-music-opus-encoder"}


@app.get("/search", response_model=List[SearchResult])
def search_tracks(q: str, limit: int = 12):
    if not q or len(q.strip()) < 2:
        raise HTTPException(status_code=400, detail="Слишком короткий поисковый запрос")
    ydl_opts = {
        "quiet": True,
        "no_warnings": True,
        "extract_flat": True,
        "skip_download": True,
    }
    results: List[SearchResult] = []
    try:
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(f"ytsearch{limit}:{q}", download=False)
            for entry in info.get("entries", []):
                if not entry:
                    continue
                duration = int(entry.get("duration") or 0)
                if duration <= 0 or duration > 900:
                    continue
                video_id = entry.get("id", "")
                raw_title = entry.get("title", "Без названия")
                uploader = entry.get("uploader") or entry.get("channel")
                title, artist = parse_title_and_artist(raw_title, uploader)
                results.append(
                    SearchResult(
                        video_id=video_id,
                        title=title,
                        artist=artist,
                        duration_sec=duration,
                        webpage_url=f"https://www.youtube.com/watch?v={video_id}",
                    )
                )
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Ошибка поиска: {str(e)}")
    return results


@app.post("/add-track")
def add_track_to_cloud(req: AddTrackRequest):
    temp_dir = tempfile.mkdtemp(prefix="cloud_music_")
    try:
        with httpx.Client(timeout=30.0) as client:
            count_resp = client.get(
                f"{SUPABASE_URL}/rest/v1/tracks?select=id",
                headers={**HEADERS, "Prefer": "count=exact", "Range": "0-0"},
            )
            if count_resp.status_code not in (200, 206):
                raise HTTPException(status_code=500, detail=f"Ошибка БД ({count_resp.status_code}): {count_resp.text}")
            content_range = count_resp.headers.get("content-range", "0/0")
            current_count = int(content_range.split("/")[-1]) if "/" in content_range and content_range.split("/")[-1].isdigit() else 0

            if current_count >= MAX_TRACKS_LIMIT:
                raise HTTPException(
                    status_code=400,
                    detail=f"Достигнут лимит медиатеки ({MAX_TRACKS_LIMIT} песен). Удалите старые треки.",
                )

        raw_audio_template = os.path.join(temp_dir, "source.%(ext)s")
        opus_output_path = os.path.join(temp_dir, "compressed.opus")

        search_query = f"{req.artist} {req.title}".strip()
        sc_opts = {
            "format": "bestaudio/best",
            "outtmpl": raw_audio_template,
            "quiet": True,
            "no_warnings": True,
            "noplaylist": True,
            "default_search": "scsearch1",
        }
        with yt_dlp.YoutubeDL(sc_opts) as ydl:
            ydl.download([f"scsearch1:{search_query}"])

        downloaded_files = [
            os.path.join(temp_dir, f)
            for f in os.listdir(temp_dir)
            if f.startswith("source.")
        ]
        if not downloaded_files:
            raise HTTPException(status_code=500, detail="Трек не найден на SoundCloud")
        source_file = downloaded_files[0]

        ffmpeg_bin = shutil.which("ffmpeg") or imageio_ffmpeg.get_ffmpeg_exe()
        ffmpeg_cmd = [
            ffmpeg_bin, "-y", "-i", source_file,
            "-vn", "-c:a", "libopus", "-b:a", "64k",
            "-vbr", "on", "-compression_level", "5",
            "-application", "audio", opus_output_path,
        ]
        proc = subprocess.run(ffmpeg_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if proc.returncode != 0 or not os.path.exists(opus_output_path):
            err_tail = proc.stderr.decode("utf-8", errors="ignore")[-200:]
            raise HTTPException(status_code=500, detail=f"Ошибка ffmpeg: {err_tail}")

        storage_filename = f"{uuid.uuid4().hex}.opus"
        with open(opus_output_path, "rb") as f:
            audio_bytes = f.read()

        with httpx.Client(timeout=60.0) as client:
            up_resp = client.post(
                f"{SUPABASE_URL}/storage/v1/object/{BUCKET_NAME}/{storage_filename}",
                headers={**HEADERS, "Content-Type": "audio/ogg"},
                content=audio_bytes,
            )
            if up_resp.status_code not in (200, 201):
                raise HTTPException(status_code=500, detail=f"Ошибка Storage ({up_resp.status_code}): {up_resp.text}")

            public_url = f"{SUPABASE_URL}/storage/v1/object/public/{BUCKET_NAME}/{storage_filename}"
            insert_data = {
                "title": req.title.strip(),
                "artist": req.artist.strip(),
                "duration_sec": req.duration_sec,
                "storage_path": storage_filename,
                "audio_url": public_url,
            }
            db_resp = client.post(
                f"{SUPABASE_URL}/rest/v1/tracks",
                headers={**HEADERS, "Content-Type": "application/json", "Prefer": "return=representation"},
                json=insert_data,
            )
            if db_resp.status_code not in (200, 201):
                raise HTTPException(status_code=500, detail=f"Ошибка записи в БД ({db_resp.status_code}): {db_resp.text}")

            saved = db_resp.json()
            return {
                "status": "success",
                "track": saved[0] if isinstance(saved, list) and saved else insert_data,
                "total_tracks": current_count + 1,
            }
    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Сбой сервера: {str(e)}")
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)
from fastapi.responses import RedirectResponse

import subprocess
from fastapi.responses import StreamingResponse

@app.get("/preview")
def preview_track(webpage_url: str):
    ydl_opts = {
        "format": "bestaudio[ext=m4a]/bestaudio/best",
        "quiet": True,
        "no_warnings": True,
    }
    with yt_dlp.YoutubeDL(ydl_opts) as ydl:
        info = ydl.extract_info(webpage_url, download=False)
        audio_url = info.get("url")
        http_headers = info.get("http_headers", {})
        if not audio_url:
            raise HTTPException(status_code=404, detail="Не удалось получить поток")

    def iter_audio():
        cmd = ["ffmpeg", "-loglevel", "error"]
        if http_headers:
            headers_str = "".join(f"{k}: {v}\r\n" for k, v in http_headers.items())
            cmd.extend(["-headers", headers_str])
        cmd.extend(["-i", audio_url, "-f", "mp3", "-b:a", "96k", "pipe:1"])
        proc = subprocess.Popen(cmd, stdout=subprocess.PIPE)
        try:
            while True:
                chunk = proc.stdout.read(32768)
                if not chunk:
                    break
                yield chunk
        finally:
            proc.kill()

    return StreamingResponse(iter_audio(), media_type="audio/mpeg")
