import os
import re
import uuid
import shutil
import tempfile
import subprocess
from typing import List, Optional

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import yt_dlp
from supabase import create_client, Client

SUPABASE_URL = os.getenv("SUPABASE_URL", "https://sfykecfaynskpjaxcood.supabase.co")
SUPABASE_KEY = os.getenv("SUPABASE_KEY", "sb_publishable_9mjKtk7or1jU_iLiW7Nj-g_bibg33pB")
BUCKET_NAME = "music"
MAX_TRACKS_LIMIT = 150

supabase: Client = create_client(SUPABASE_URL, SUPABASE_KEY)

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
    count_resp = supabase.table("tracks").select("id", count="exact").execute()
    current_count = count_resp.count or 0
    if current_count >= MAX_TRACKS_LIMIT:
        raise HTTPException(
            status_code=400,
            detail=f"Достигнут лимит медиатеки ({MAX_TRACKS_LIMIT} песен). Удалите старые треки.",
        )

    temp_dir = tempfile.mkdtemp(prefix="cloud_music_")
    raw_audio_template = os.path.join(temp_dir, "source.%(ext)s")
    opus_output_path = os.path.join(temp_dir, "compressed.opus")

    try:
        ydl_opts = {
            "format": "bestaudio/best",
            "outtmpl": raw_audio_template,
            "quiet": True,
            "no_warnings": True,
            "noplaylist": True,
        }
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            ydl.download([req.webpage_url])

        downloaded_files = [
            os.path.join(temp_dir, f)
            for f in os.listdir(temp_dir)
            if f.startswith("source.")
        ]
        if not downloaded_files:
            raise HTTPException(status_code=500, detail="Не удалось скачать аудиодорожку")
        source_file = downloaded_files[0]

        ffmpeg_cmd = [
            "ffmpeg", "-y", "-i", source_file,
            "-vn", "-c:a", "libopus", "-b:a", "64k",
            "-vbr", "on", "-compression_level", "10",
            "-application", "audio", opus_output_path,
        ]
        proc = subprocess.run(ffmpeg_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if proc.returncode != 0 or not os.path.exists(opus_output_path):
            raise HTTPException(status_code=500, detail="Ошибка сжатия аудио в формат Opus")

        storage_filename = f"{uuid.uuid4().hex}.opus"
        with open(opus_output_path, "rb") as f:
            audio_bytes = f.read()

        supabase.storage.from_(BUCKET_NAME).upload(
            path=storage_filename,
            file=audio_bytes,
            file_options={"content-type": "audio/ogg"},
        )

        public_url = supabase.storage.from_(BUCKET_NAME).get_public_url(storage_filename)
        insert_data = {
            "title": req.title.strip(),
            "artist": req.artist.strip(),
            "duration_sec": req.duration_sec,
            "storage_path": storage_filename,
            "audio_url": public_url,
        }
        db_resp = supabase.table("tracks").insert(insert_data).execute()
        return {
            "status": "success",
            "track": db_resp.data[0] if db_resp.data else insert_data,
            "total_tracks": current_count + 1,
        }
    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)
