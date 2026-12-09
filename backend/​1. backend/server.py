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

# =====================================================================
# КОНФИГУРАЦИЯ (ВСТАВЬТЕ СВОИ ДАННЫЕ SUPABASE СЮДА)
# =====================================================================
SUPABASE_URL = "https://sfykecfaynskpjaxcood.supabase.co"
SUPABASE_KEY = "sb_publishable_9mjKtk7or1jU_iLiW7Nj-g_bibg33pB"
BUCKET_NAME = "music"
MAX_TRACKS_LIMIT = 150
OPUS_BITRATE = "64k"
# =====================================================================

supabase: Client = create_client(SUPABASE_URL, SUPABASE_KEY)

app = FastAPI(title="Personal Cloud Music Backend", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


class SearchResultItem(BaseModel):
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


def clean_track_metadata(raw_title: str, uploader: str) -> tuple[str, str]:
    """Очищает название от мусора вроде (Official Video) и разделяет на Исполнителя и Название."""
    cleaned = re.sub(
        r"\s*[\(\[](official\s*(music\s*)?video|audio|lyrics|lyric\s*video|hd|4k|hq|visualizer)[\)\]]",
        "",
        raw_title,
        flags=re.IGNORECASE,
    ).strip()

    if " - " in cleaned:
        parts = cleaned.split(" - ", 1)
        artist = parts[0].strip()
        title = parts[1].strip()
        return artist or uploader, title or cleaned

    clean_uploader = re.sub(r"\s*-\s*Topic$", "", uploader, flags=re.IGNORECASE).strip()
    return clean_uploader or "Неизвестный исполнитель", cleaned


@app.get("/health")
def health_check():
    return {"status": "ok", "limit": MAX_TRACKS_LIMIT}


@app.get("/search", response_model=List[SearchResultItem])
def search_tracks(q: str):
    if not q or len(q.strip()) < 2:
        raise HTTPException(status_code=400, detail="Слишком короткий поисковый запрос")

    ydl_opts = {
        "quiet": True,
        "no_warnings": True,
        "extract_flat": True,
        "skip_download": True,
    }

    results: List[SearchResultItem] = []
    try:
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(f"ytsearch12:{q}", download=False)
            entries = info.get("entries", []) if info else []

            for entry in entries:
                if not entry:
                    continue
                duration = int(entry.get("duration") or 0)
                # Отсекаем стримы (duration == 0) и часовые миксы (> 15 мин)
                if duration <= 0 or duration > 900:
                    continue

                raw_title = entry.get("title") or "Без названия"
                uploader = entry.get("uploader") or entry.get("channel") or "Unknown"
                artist, title = clean_track_metadata(raw_title, uploader)
                video_id = entry.get("id")
                url = entry.get("url") or f"https://www.youtube.com/watch?v={video_id}"

                results.append(
                    SearchResultItem(
                        video_id=video_id,
                        title=title,
                        artist=artist,
                        duration_sec=duration,
                        webpage_url=url,
                    )
                )
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Ошибка поиска: {str(e)}")

    return results


@app.post("/add_track")
def add_track(req: AddTrackRequest):
    # 1. Проверка лимита 150 треков в базе
    count_resp = supabase.table("tracks").select("id", count="exact").execute()
    current_count = count_resp.count if count_resp.count is not None else len(count_resp.data)

    if current_count >= MAX_TRACKS_LIMIT:
        raise HTTPException(
            status_code=403,
            detail=f"Достигнут лимит медиатеки ({MAX_TRACKS_LIMIT} треков). Удалите старые треки.",
        )

    temp_dir = tempfile.mkdtemp(prefix="cloud_music_")
    try:
        raw_template = os.path.join(temp_dir, "source.%(ext)s")
        file_uuid = str(uuid.uuid4())
        final_ogg_path = os.path.join(temp_dir, f"{file_uuid}.ogg")

        # 2. Скачивание лучшего аудиопотока через yt-dlp во временную папку
        ydl_opts = {
            "format": "bestaudio/best",
            "outtmpl": raw_template,
            "quiet": True,
            "no_warnings": True,
            "noplaylist": True,
        }

        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            info = ydl.extract_info(req.webpage_url, download=True)
            downloaded_file = ydl.prepare_filename(info)

        if not os.path.exists(downloaded_file):
            raise HTTPException(status_code=500, detail="Не удалось скачать исходное аудио")

        # 3. Сжатие через FFmpeg в Opus / OGG (64 кбит/с, 48kHz, оптимизация для музыки)
        ffmpeg_cmd = [
            "ffmpeg",
            "-y",
            "-i",
            downloaded_file,
            "-vn",
            "-c:a",
            "libopus",
            "-b:a",
            OPUS_BITRATE,
            "-vbr",
            "on",
            "-compression_level",
            "10",
            "-application",
            "audio",
            final_ogg_path,
        ]
        process = subprocess.run(ffmpeg_cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if process.returncode != 0 or not os.path.exists(final_ogg_path):
            raise HTTPException(
                status_code=500,
                detail=f"Ошибка сжатия FFmpeg: {process.stderr.decode('utf-8', errors='ignore')[:200]}",
            )

        # 4. Загрузка сжатого .ogg в Supabase Storage
        storage_path = f"tracks/{file_uuid}.ogg"
        with open(final_ogg_path, "rb") as f:
            supabase.storage.from_(BUCKET_NAME).upload(
                path=storage_path,
                file=f,
                file_options={"content-type": "audio/ogg", "x-upsert": "true"},
            )

        # Получаем публичный URL
        audio_url = supabase.storage.from_(BUCKET_NAME).get_public_url(storage_path)

        # 5. Запись метаданных в таблицу tracks
        insert_data = {
            "title": req.title.strip(),
            "artist": req.artist.strip(),
            "duration_sec": req.duration_sec,
            "audio_url": audio_url,
            "storage_path": storage_path,
        }
        db_resp = supabase.table("tracks").insert(insert_data).execute()

        if not db_resp.data:
            # Откатываем файл из Storage если БД не приняла запись
            supabase.storage.from_(BUCKET_NAME).remove([storage_path])
            raise HTTPException(status_code=500, detail="Ошибка сохранения трека в базу данных")

        return {"status": "success", "track": db_resp.data[0]}

    except HTTPException:
        raise
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Внутренняя ошибка сервера: {str(e)}")
    finally:
        # 6. Гарантированное удаление временных файлов с диска сервера
        shutil.rmtree(temp_dir, ignore_errors=True)


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="0.0.0.0", port=8000)
