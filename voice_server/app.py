"""Voice analysis API for Smart Glove: one held "Aaaa" in, transparent measures out.

Audio is processed in memory and never stored or logged. Errors carry a stable `code`; the app turns
it into advice in the user's language.
"""

from __future__ import annotations

import asyncio
import logging
import os
from contextlib import asynccontextmanager
from typing import Any

from fastapi import FastAPI, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from starlette.datastructures import UploadFile
from starlette.formparsers import MultiPartException, MultiPartParser

from features import Measures, RecordingError, decode, measure
from scoring import INDEX_VERSION, report
from security import Authenticator, AuthError, RateLimiter

API_VERSION = 3
MAX_UPLOAD_BYTES = 2 * 1024 * 1024  # 15 s of 16 kHz mono WAV is 0.5 MB
MAX_WAITING = 8

log = logging.getLogger("voice")

# Nothing is spooled to disk: the largest accepted recording stays in memory.
MultiPartParser.spool_max_size = MAX_UPLOAD_BYTES + 65_536


class ApiError(Exception):
    def __init__(self, status: int, code: str, detail: str, headers: dict[str, str] | None = None) -> None:
        super().__init__(code)
        self.status, self.code, self.detail, self.headers = status, code, detail, headers


def _client_ip(request: Request) -> str:
    # Behind Render's proxy the socket address is the proxy itself. A forged header can only dodge
    # this coarse limit; signed-in users are limited by account as well.
    forwarded = request.headers.get("x-forwarded-for", "")
    return forwarded.split(",")[0].strip() or (request.client.host if request.client else "unknown")


async def _read_file(request: Request) -> bytes:
    """The uploaded `file`, read only after the caller was authenticated and with a hard size limit."""
    too_large = ApiError(413, "too_large", "The recording is larger than 2 MB.")
    limit = MAX_UPLOAD_BYTES + 4096  # room for the multipart headers
    length = request.headers.get("content-length", "")
    if length.isdigit() and int(length) > limit:
        raise too_large
    if not request.headers.get("content-type", "").startswith("multipart/form-data"):
        raise ApiError(415, "unsupported_format", "Send the recording as multipart/form-data, field `file`.")

    async def limited():
        total = 0
        async for chunk in request.stream():
            total += len(chunk)
            if total > limit:
                raise too_large
            yield chunk

    try:
        form = await MultiPartParser(request.headers, limited(), max_files=1, max_fields=2).parse()
    except (MultiPartException, KeyError):
        raise ApiError(400, "corrupt", "The upload could not be read.") from None
    try:
        file = form.get("file")
        if not isinstance(file, UploadFile):
            raise ApiError(400, "empty", "The upload has no `file`.")
        return await file.read()
    finally:
        await form.close()


def create_app(
    auth: Authenticator | None = None,
    *,
    origins: list[str] | None = None,
    per_user: RateLimiter | None = None,
    per_ip: RateLimiter | None = None,
) -> FastAPI:
    auth = auth or Authenticator.from_env()
    if origins is None:
        origins = [o.strip() for o in os.getenv("ALLOWED_ORIGINS", "https://seress26.github.io").split(",") if o.strip()]
    per_user = per_user or RateLimiter(20, 600)
    per_ip = per_ip or RateLimiter(60, 600)
    rejected = RateLimiter(20, 600)
    slots = asyncio.Semaphore(max(1, (os.cpu_count() or 1) - 1))
    waiting = 0

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        if auth.mode == "not_configured":
            log.error("SUPABASE_URL is missing: every analysis request will be refused.")
        elif auth.dev_open:
            log.warning("Sign-in checks are OFF (VOICE_DEV_NO_AUTH=1). Local development only.")
        yield

    docs = {} if auth.dev_open else {"docs_url": None, "redoc_url": None, "openapi_url": None}
    app = FastAPI(title="Smart Glove voice analysis", version=str(API_VERSION), lifespan=lifespan, **docs)
    app.add_middleware(
        CORSMiddleware,
        allow_origins=origins,
        allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?" if auth.dev_open else None,
        allow_methods=["GET", "POST"],
        allow_headers=["Authorization", "Content-Type"],
        max_age=3600,
    )

    @app.middleware("http")
    async def security_headers(request: Request, call_next):
        response = await call_next(request)
        response.headers.update(
            {
                "Cache-Control": "no-store",
                "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
                "Referrer-Policy": "no-referrer",
                "Strict-Transport-Security": "max-age=31536000",
                "X-Content-Type-Options": "nosniff",
            }
        )
        return response

    def error(status: int, code: str, detail: str, headers: dict[str, str] | None = None) -> JSONResponse:
        return JSONResponse({"code": code, "detail": detail}, status, headers)

    @app.exception_handler(ApiError)
    async def on_api_error(_: Request, e: ApiError) -> JSONResponse:
        return error(e.status, e.code, e.detail, e.headers)

    @app.exception_handler(Exception)
    async def on_crash(_: Request, e: Exception) -> JSONResponse:
        log.exception("Unexpected error", exc_info=e)
        return error(500, "server_error", "The analysis failed.")

    @app.get("/health")
    async def health() -> JSONResponse:
        """Cheap on purpose: the app calls it to wake a sleeping server."""
        ready = auth.mode != "not_configured"
        return JSONResponse(
            {"status": "ok" if ready else "not_configured", "api": API_VERSION, "index": INDEX_VERSION, "auth": auth.mode},
            200 if ready else 503,
        )

    @app.post("/analyze-voice")
    async def analyze_voice(request: Request) -> dict[str, Any]:
        nonlocal waiting
        ip = _client_ip(request)
        wait = rejected.wait(ip, count=False) or per_ip.wait(ip)
        if wait:
            raise ApiError(429, "rate_limited", "Too many requests.", {"Retry-After": str(wait)})
        try:
            user = await auth.user_id(request.headers.get("authorization"))
        except AuthError as e:
            if e.status in (401, 403):
                rejected.wait(ip)
            headers = {"WWW-Authenticate": "Bearer"} if e.status == 401 else None
            raise ApiError(e.status, e.code, "Sign in again and retry." if e.status < 500 else "Try again later.", headers) from None
        wait = per_user.wait(user)
        if wait:
            raise ApiError(429, "rate_limited", "Too many recordings.", {"Retry-After": str(wait)})

        raw = await _read_file(request)
        if waiting >= MAX_WAITING:
            raise ApiError(503, "busy", "The server is busy.", {"Retry-After": "10"})
        waiting += 1
        try:
            async with slots:
                return report(await run_in_threadpool(_analyze, raw))
        except RecordingError as e:
            raise ApiError(400 if e.code in ("empty", "corrupt", "unsupported_format") else 422, e.code, str(e)) from None
        finally:
            waiting -= 1

    return app


def _analyze(raw: bytes) -> Measures:
    return measure(decode(raw))


app = create_app()
