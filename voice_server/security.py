"""Who may use the server, and how often. Fails closed: without configuration nobody gets in."""

from __future__ import annotations

import asyncio
import hashlib
import logging
import os
import time
from collections import OrderedDict, deque

import httpx
import jwt

log = logging.getLogger("voice")

JWKS_TTL_S = 600  # Supabase serves the keys with a 10-minute cache
USER_CHECK_TTL_S = 300
ALGORITHMS = {"ES256": "EC", "RS256": "RSA"}


class AuthError(Exception):
    """`status` and `code` go to the client; nothing about the cause does."""

    def __init__(self, status: int, code: str) -> None:
        super().__init__(code)
        self.status = status
        self.code = code


class Authenticator:
    """Checks the Supabase access token that the app already has for the signed-in user."""

    def __init__(self, *, supabase_url: str = "", publishable_key: str = "", dev_open: bool = False, client: httpx.AsyncClient | None = None):
        self._base = supabase_url.rstrip("/")
        self._key = publishable_key
        self.dev_open = dev_open
        self._client = client or httpx.AsyncClient(timeout=8)
        self._keys: dict[str, dict] = {}
        self._keys_at = -1e9
        self._lock = asyncio.Lock()
        self._users: OrderedDict[str, tuple[float, str | None]] = OrderedDict()

    @classmethod
    def from_env(cls) -> Authenticator:
        dev = os.getenv("VOICE_DEV_NO_AUTH") == "1"
        if dev and os.getenv("RENDER"):  # set by Render on every hosted service
            log.error("VOICE_DEV_NO_AUTH is only for local development and is ignored here.")
            dev = False
        return cls(
            supabase_url=os.getenv("SUPABASE_URL", "").strip(),
            publishable_key=os.getenv("SUPABASE_PUBLISHABLE_KEY", "").strip(),
            dev_open=dev,
        )

    @property
    def mode(self) -> str:
        return "dev_open" if self.dev_open else ("supabase" if self._base else "not_configured")

    async def user_id(self, authorization: str | None) -> str:
        if self.dev_open:
            return "dev"
        if not self._base:
            raise AuthError(503, "auth_not_configured")
        scheme, _, token = (authorization or "").partition(" ")
        if scheme.lower() != "bearer" or not token or len(token) > 8192:
            raise AuthError(401, "sign_in_required")
        try:
            header = jwt.get_unverified_header(token)
        except jwt.PyJWTError:
            raise AuthError(401, "sign_in_required") from None
        if header.get("alg") in ALGORITHMS:
            return await self._from_signature(token, header)
        # Projects still on the shared secret publish no keys: ask the auth server instead.
        return await self._from_auth_server(token)

    async def _from_signature(self, token: str, header: dict) -> str:
        key = await self._key_for(str(header.get("kid")))
        algorithm = header["alg"]
        if key is None or key.get("kty") != ALGORITHMS[algorithm]:
            raise AuthError(401, "sign_in_required")
        try:
            claims = jwt.decode(
                token,
                jwt.PyJWK(key, algorithm=algorithm).key,
                algorithms=[algorithm],
                audience="authenticated",
                issuer=f"{self._base}/auth/v1",
                leeway=30,
                options={"require": ["exp", "sub", "iss", "aud"]},
            )
        except jwt.PyJWTError:
            raise AuthError(401, "sign_in_required") from None
        if claims.get("role") != "authenticated" or claims.get("is_anonymous"):
            raise AuthError(403, "account_required")
        return str(claims["sub"])

    async def _key_for(self, kid: str) -> dict | None:
        now = time.monotonic()
        age = now - self._keys_at
        # A new key is picked up quickly, but random key ids cannot make us hammer the auth server.
        if age > JWKS_TTL_S or (kid not in self._keys and age > 30):
            async with self._lock:
                if now - self._keys_at > (JWKS_TTL_S if kid in self._keys else 30):
                    try:
                        r = await self._client.get(f"{self._base}/auth/v1/.well-known/jwks.json")
                        r.raise_for_status()
                        self._keys = {k["kid"]: k for k in r.json().get("keys", []) if "kid" in k}
                        self._keys_at = time.monotonic()
                    except (httpx.HTTPError, ValueError, KeyError):
                        if not self._keys:
                            raise AuthError(503, "auth_unavailable") from None
        return self._keys.get(kid)

    async def _from_auth_server(self, token: str) -> str:
        digest = hashlib.sha256(token.encode()).hexdigest()
        now = time.monotonic()
        cached = self._users.get(digest)
        if cached and cached[0] > now:
            if cached[1] is None:
                raise AuthError(401, "sign_in_required")
            return cached[1]
        try:
            r = await self._client.get(f"{self._base}/auth/v1/user", headers={"apikey": self._key, "Authorization": f"Bearer {token}"})
        except httpx.HTTPError:
            raise AuthError(503, "auth_unavailable") from None
        user = None
        if r.status_code == 200:
            body = r.json()
            user = None if body.get("is_anonymous") else body.get("id")
        elif r.status_code >= 500 or r.status_code == 429:
            raise AuthError(503, "auth_unavailable")
        self._users[digest] = (now + (USER_CHECK_TTL_S if user else 30), user)
        while len(self._users) > 2000:
            self._users.popitem(last=False)
        if user is None:
            raise AuthError(401, "sign_in_required")
        return user


class RateLimiter:
    """Sliding window in memory. Enough for the single instance this service runs on."""

    def __init__(self, limit: int, per_seconds: int, clock=time.monotonic) -> None:
        self.limit = limit
        self.per_seconds = per_seconds
        self._clock = clock
        self._hits: OrderedDict[str, deque[float]] = OrderedDict()

    def wait(self, key: str, *, count: bool = True) -> int:
        """0 if allowed, otherwise the seconds to wait."""
        now = self._clock()
        hits = self._hits.setdefault(key, deque())
        self._hits.move_to_end(key)
        while hits and hits[0] <= now - self.per_seconds:
            hits.popleft()
        if len(hits) >= self.limit:
            return int(hits[0] + self.per_seconds - now) + 1
        if count:
            hits.append(now)
        while len(self._hits) > 10_000:
            self._hits.popitem(last=False)
        return 0
