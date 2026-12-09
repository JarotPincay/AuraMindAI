import re
from html import unescape
from typing import Annotated

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel

from backend.app.core.config import settings
from backend.app.core.deps import get_current_user


router = APIRouter(
    prefix="/music", tags=["Música"], dependencies=[Depends(get_current_user)]
)
_VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}")
_SEARCH_URL = "https://www.googleapis.com/youtube/v3/search"


class MusicResult(BaseModel):
    video_id: str
    title: str
    channel: str


class MusicSearchResponse(BaseModel):
    results: list[MusicResult]


@router.get("/search", response_model=MusicSearchResponse)
async def search_music(q: Annotated[str, Query(min_length=2, max_length=160)]):
    query = q.strip()
    if len(query) < 2:
        raise HTTPException(422, "Escribe el nombre de una canción o artista.")
    if not settings.YOUTUBE_API_KEY:
        raise HTTPException(503, "La búsqueda de YouTube aún no está configurada.")
    try:
        async with httpx.AsyncClient(timeout=10) as client:
            response = await client.get(
                _SEARCH_URL,
                params={
                    "part": "snippet",
                    "type": "video",
                    "videoCategoryId": "10",
                    "videoEmbeddable": "true",
                    "videoSyndicated": "true",
                    "maxResults": 5,
                    "q": query,
                },
                headers={"X-Goog-Api-Key": settings.YOUTUBE_API_KEY},
            )
            response.raise_for_status()
            items = response.json()["items"]
            if not isinstance(items, list):
                raise ValueError("Invalid search response")
    except (httpx.HTTPError, ValueError, KeyError, TypeError):
        raise HTTPException(503, "YouTube no pudo buscar canciones en este momento.") from None

    results = []
    for item in items:
        if not isinstance(item, dict):
            continue
        identifier = item.get("id")
        snippet = item.get("snippet")
        if not isinstance(identifier, dict) or not isinstance(snippet, dict):
            continue
        video_id = identifier.get("videoId", "")
        if not isinstance(video_id, str) or not _VIDEO_ID.fullmatch(video_id):
            continue
        results.append(MusicResult(
            video_id=video_id,
            title=unescape(str(snippet.get("title") or "Vídeo de YouTube")),
            channel=unescape(str(snippet.get("channelTitle") or "")),
        ))
    return MusicSearchResponse(results=results)
