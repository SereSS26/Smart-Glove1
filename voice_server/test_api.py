"""End-to-end checks of the voice API: python -m pytest

Voices are synthesised, so the tests need no network and no dataset. If train.py was run before, the
last test also checks the healthy phone recordings it downloaded.
"""

from __future__ import annotations

import io
import time
from pathlib import Path

import httpx
import jwt
import numpy as np
import pytest
import soundfile as sf
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

import scoring
from app import create_app
from augment import phone
from features import RecordingError, decode, measure
from security import Authenticator, RateLimiter

SR = 16_000
PROJECT = "https://project.supabase.co"


def vowel(seconds=5.0, f0=140.0, pitch=0.0, loudness=0.0, rate=5.0, noise=0.002, seed=0) -> np.ndarray:
    """A held "Aaaa": harmonics shaped by the formants of /a/, with natural jitter and optional tremor."""
    rng = np.random.default_rng(seed)
    t = np.arange(int(seconds * SR)) / SR
    drift = np.cumsum(rng.standard_normal(len(t))) / np.sqrt(SR)
    drift -= np.convolve(drift, np.ones(SR // 2) / (SR // 2), "same")
    f = f0 * (1 + pitch * np.sin(2 * np.pi * rate * t) + 0.003 * drift)
    phase = 2 * np.pi * np.cumsum(f) / SR
    voice = np.zeros_like(t)
    for k in range(1, int(3800 / f0)):
        gain = sum(a / (1 + ((k * f0 - c) / w) ** 2) for c, w, a in ((730, 90, 1), (1090, 110, 0.6), (2440, 160, 0.25)))
        voice += gain / np.sqrt(k) * np.sin(k * phase)
    voice *= 1 + loudness * np.sin(2 * np.pi * rate * t)
    voice *= np.minimum(1, np.minimum(t, t[-1] - t) / 0.05) / np.abs(voice).max() * 0.5
    room = np.zeros(SR // 2)
    x = np.concatenate([room, voice, room])
    return x + noise * rng.standard_normal(len(x))


def wav(x: np.ndarray, sr: int = SR, **kwargs) -> bytes:
    out = io.BytesIO()
    sf.write(out, x, sr, format="WAV", subtype="PCM_16", **kwargs)
    return out.getvalue()


def post(client: TestClient, raw: bytes, token: str | None = None):
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    return client.post("/analyze-voice", files={"file": ("a.wav", raw, "audio/wav")}, headers=headers)


@pytest.fixture
def client() -> TestClient:
    return TestClient(create_app(Authenticator(dev_open=True), per_user=RateLimiter(1000, 1), per_ip=RateLimiter(1000, 1)))


# ---------------------------------------------------------------------------------- the measurement


def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json() == {"status": "ok", "api": 3, "index": scoring.INDEX_VERSION, "auth": "dev_open"}


@pytest.mark.parametrize("f0", [90, 140, 220, 300])
def test_steady_voice_scores_low(client, f0):
    body = post(client, wav(vowel(f0=f0))).json()
    assert body["index"] <= 10 and body["band"] == "usual" and body["tremor_hz"] is None
    assert body["quality"] == {"level": "good", "issues": []}
    assert body["measures"]["f0_hz"] == pytest.approx(f0, rel=0.02)


def test_steady_voice_on_a_bad_phone_is_never_alarming():
    scores = []
    for seed in range(25):
        x = phone(vowel(f0=110 + 6 * seed, seed=seed), np.random.default_rng(seed))
        try:
            scores.append(scoring.index(measure(x)))
        except RecordingError as e:
            assert e.code in {"noisy", "not_sustained", "voice_too_short"}
    assert len(scores) >= 15
    assert max(scores) <= scoring.USUAL_MAX


@pytest.mark.parametrize("rate", [4.0, 5.0, 6.5])
def test_pitch_tremor_is_measured(client, rate):
    steady = post(client, wav(vowel())).json()
    body = post(client, wav(vowel(pitch=0.04, rate=rate))).json()
    assert body["index"] >= steady["index"] + 30 and body["band"] != "usual"
    assert body["tremor_hz"] == pytest.approx(rate, abs=0.3)
    assert body["measures"]["f0_tremor_pct"] == pytest.approx(4.0, rel=0.15)


def test_loudness_tremor_is_measured(client):
    body = post(client, wav(vowel(loudness=0.45))).json()
    assert body["band"] != "usual" and body["tremor_hz"] == pytest.approx(5.0, abs=0.3)
    assert body["measures"]["amp_tremor_pct"] == pytest.approx(45, rel=0.15)


def test_index_grows_with_the_tremor(client):
    scores = [post(client, wav(vowel(pitch=p, loudness=5 * p))).json()["index"] for p in (0, 0.01, 0.02, 0.04, 0.08)]
    assert scores == sorted(scores) and scores[-1] >= 70


def test_tremor_survives_a_phone():
    clean = measure(vowel(pitch=0.04))
    for seed in range(8):
        m = measure(phone(vowel(pitch=0.04), np.random.default_rng(seed), snr_db=18))
        assert m.f0_tremor_pct == pytest.approx(clean.f0_tremor_pct, rel=0.25)
        assert m.f0_tremor_hz == pytest.approx(5.0, abs=0.3)


def test_other_sample_rates_and_stereo():
    x = vowel()
    for sr in (8_000, 44_100, 48_000):
        at = np.interp(np.arange(int(len(x) * sr / SR)) / sr, np.arange(len(x)) / SR, x)
        assert measure(decode(wav(np.column_stack([at, at]), sr))).f0_hz == pytest.approx(140, rel=0.02)


# ---------------------------------------------------------------------------------- bad recordings


def _words() -> np.ndarray:
    voice = vowel(5.0)
    talking = (np.arange(len(voice)) / SR % 0.5) < 0.32  # a pause after every syllable
    return voice * np.convolve(talking, np.ones(320) / 320, "same")


NOISE = np.random.default_rng(1).standard_normal(5 * SR)
BAD = {
    "nothing": (b"", 400, "empty"),
    "random bytes": (b"not audio at all" * 200, 400, "unsupported_format"),
    "text called wav": (b"RIFF\x00\x00\x00\x00WAVEgarbage", 400, "corrupt"),
    "html": (b"<html><script>alert(1)</script></html>", 400, "unsupported_format"),
    "half a second": (wav(vowel()[: SR // 2]), 422, "too_short"),
    "sixteen seconds": (wav(vowel(15.5)), 422, "too_long"),
    "silence": (wav(np.zeros(5 * SR)), 422, "silence"),
    "white noise": (wav(NOISE * 0.1), 422, "no_voice"),
    "one second of voice": (wav(vowel(1.0)), 422, "voice_too_short"),
    "separate words": (wav(_words()), 422, "not_sustained"),
    "distorted": (wav(np.clip(vowel() * 8, -1, 1)), 422, "clipped"),
    "very noisy": (wav(np.clip(vowel(noise=0.12), -1, 1)), 422, "noisy"),
}


@pytest.mark.parametrize("name", BAD)
def test_bad_recordings_get_a_reason(client, name):
    raw, status, code = BAD[name]
    r = post(client, raw)
    assert (r.status_code, r.json()["code"]) == (status, code)
    assert set(r.json()) == {"code", "detail"}
    assert "Traceback" not in r.text and "/" not in r.json()["detail"].replace("multipart/form-data", "")


def test_upload_limits(client):
    assert post(client, b"RIFF" + b"0" * (2 * 1024 * 1024 + 8192)).status_code == 413

    def endless():
        yield b'--x\r\nContent-Disposition: form-data; name="file"; filename="a.wav"\r\n\r\n'
        for _ in range(100):
            yield b"0" * 65_536

    r = client.post("/analyze-voice", content=endless(), headers={"Content-Type": "multipart/form-data; boundary=x"})
    assert (r.status_code, r.json()["code"]) == (413, "too_large")
    r = client.post("/analyze-voice", content=b"abc", headers={"Content-Type": "audio/wav"})
    assert r.status_code == 415
    r = client.post("/analyze-voice", data={"other": "field"}, files={"wrong": ("a.wav", b"x")})
    assert (r.status_code, r.json()["code"]) == (400, "empty")


def test_a_small_file_cannot_hide_hours_of_audio():
    out = io.BytesIO()
    sf.write(out, np.zeros(SR * 3600, dtype="float32"), SR, format="FLAC")
    assert len(out.getvalue()) < 2 * 1024 * 1024
    with pytest.raises(RecordingError) as e:
        decode(out.getvalue())
    assert e.value.code == "too_long"


# ---------------------------------------------------------------------------------- who may use it


class FakeSupabase:
    """Signs tokens like a Supabase project and counts the requests it gets."""

    def __init__(self) -> None:
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.key_requests = self.user_requests = 0
        self.publishes_keys = True
        self.down = False

    def token(self, *, key=None, alg="ES256", kid="k1", **claims) -> str:
        body = {
            "sub": "user-1", "role": "authenticated", "aud": "authenticated",
            "iss": f"{PROJECT}/auth/v1", "exp": time.time() + 600, "is_anonymous": False, **claims,
        }  # fmt: skip
        return jwt.encode({k: v for k, v in body.items() if v is not None}, key or self.key, algorithm=alg, headers={"kid": kid})

    def answer(self, request: httpx.Request) -> httpx.Response:
        if self.down:
            raise httpx.ConnectError("down")
        if request.url.path.endswith("jwks.json"):
            self.key_requests += 1
            public = jwt.algorithms.ECAlgorithm.to_jwk(self.key.public_key(), as_dict=True)
            return httpx.Response(200, json={"keys": [public | {"kid": "k1", "alg": "ES256"}] if self.publishes_keys else []})
        self.user_requests += 1
        assert request.headers["apikey"] == "public-key"
        good = request.headers["Authorization"] == f"Bearer {LEGACY}"
        return httpx.Response(200, json={"id": "user-2"}) if good else httpx.Response(403, json={})


LEGACY_SECRET = "an old project secret that is long enough"
LEGACY = jwt.encode({"sub": "user-2", "role": "authenticated"}, LEGACY_SECRET, algorithm="HS256")


@pytest.fixture
def supabase():
    return FakeSupabase()


@pytest.fixture
def secured(supabase):
    auth = Authenticator(
        supabase_url=PROJECT, publishable_key="public-key", client=httpx.AsyncClient(transport=httpx.MockTransport(supabase.answer))
    )
    return TestClient(create_app(auth, origins=["https://seress26.github.io"], per_user=RateLimiter(5, 600), per_ip=RateLimiter(100, 600)))


STEADY = wav(vowel())


def test_signed_in_user_is_accepted(secured, supabase):
    for _ in range(3):
        assert post(secured, STEADY, supabase.token()).status_code == 200
    assert supabase.key_requests == 1  # the keys are cached


def test_strangers_are_refused(secured, supabase):
    other = ec.generate_private_key(ec.SECP256R1())
    bad = {
        "no token": None,
        "garbage": "abc",
        "signed by someone else": supabase.token(key=other),
        "expired": supabase.token(exp=time.time() - 120),
        "another project": supabase.token(iss="https://other.supabase.co/auth/v1"),
        "another audience": supabase.token(aud="anon"),
        "no expiry": supabase.token(exp=None),
        "unsigned": jwt.encode({"sub": "x"}, None, algorithm="none"),
        "unknown key": supabase.token(kid="k2"),
    }
    for name, token in bad.items():
        r = post(secured, STEADY, token)
        assert (r.status_code, r.json()["code"]) == (401, "sign_in_required"), name
        assert r.headers["WWW-Authenticate"] == "Bearer"
    assert supabase.key_requests == 1  # invented key ids do not reach the auth server


def test_only_real_accounts(secured, supabase):
    for claims in ({"role": "anon"}, {"role": "service_role"}, {"is_anonymous": True}):
        assert post(secured, STEADY, supabase.token(**claims)).status_code == 403


def test_projects_with_a_shared_secret_are_checked_online(secured, supabase):
    supabase.publishes_keys = False
    for _ in range(3):
        assert post(secured, STEADY, LEGACY).status_code == 200
    assert supabase.user_requests == 1  # the answer is cached
    forged = jwt.encode({"sub": "user-2", "role": "authenticated"}, "guess" * 10, algorithm="HS256")
    assert post(secured, STEADY, forged).status_code == 401


def test_auth_server_down_is_not_the_users_fault(secured, supabase):
    supabase.down = True
    r = post(secured, STEADY, supabase.token())
    assert (r.status_code, r.json()["code"]) == (503, "auth_unavailable")


def test_refuses_everyone_without_configuration(monkeypatch):
    for name in ("SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "VOICE_DEV_NO_AUTH"):
        monkeypatch.delenv(name, raising=False)
    client = TestClient(create_app())
    assert client.get("/health").status_code == 503
    assert (post(client, STEADY).status_code, post(client, STEADY).json()["code"]) == (503, "auth_not_configured")
    monkeypatch.setenv("VOICE_DEV_NO_AUTH", "1")
    assert Authenticator.from_env().dev_open
    monkeypatch.setenv("RENDER", "true")
    assert not Authenticator.from_env().dev_open


def test_the_body_is_not_read_before_sign_in(secured):
    def body():
        yield b"x"
        raise AssertionError("read the upload of a stranger")

    r = secured.post("/analyze-voice", content=body(), headers={"Content-Type": "multipart/form-data; boundary=x"})
    assert r.status_code == 401


def test_rate_limits(secured, supabase):
    codes = [post(secured, STEADY, supabase.token()).status_code for _ in range(6)]
    assert codes == [200] * 5 + [429]
    assert post(secured, STEADY, supabase.token(sub="user-9")).status_code == 200  # others are not affected
    r = post(secured, STEADY, supabase.token())
    assert r.json()["code"] == "rate_limited" and 0 < int(r.headers["Retry-After"]) <= 601


def test_repeated_strangers_are_blocked_by_address(secured):
    codes = [post(secured, STEADY, "abc").status_code for _ in range(22)]
    assert codes == [401] * 20 + [429] * 2


def test_rate_limiter_forgets_old_hits():
    now = [0.0]
    limiter = RateLimiter(2, 10, clock=lambda: now[0])
    assert [limiter.wait("a") for _ in range(3)] == [0, 0, 11]
    now[0] = 10.5
    assert limiter.wait("a") == 0


def test_browser_rules(secured):
    ask = {"Access-Control-Request-Method": "POST", "Access-Control-Request-Headers": "authorization"}
    allowed = secured.options("/analyze-voice", headers={"Origin": "https://seress26.github.io", **ask})
    assert allowed.headers["access-control-allow-origin"] == "https://seress26.github.io"
    assert "access-control-allow-origin" not in secured.options("/analyze-voice", headers={"Origin": "https://evil.example", **ask}).headers
    headers = secured.get("/health").headers
    assert headers["x-content-type-options"] == "nosniff" and headers["cache-control"] == "no-store"
    assert "default-src 'none'" in headers["content-security-policy"]
    assert secured.get("/docs").status_code == 404 and secured.get("/openapi.json").status_code == 404


# ---------------------------------------------------------------------------------- the research model


def test_a_model_that_failed_is_never_used():
    m = measure(vowel())
    result = scoring.research_signal(m, {"released": False, "external_phone": {"auc": 0.5}, "model": {}})
    assert result == {"available": False, "reason": "failed_phone_test", "phone_auc": 0.5}
    assert scoring.research_signal(m, {})["reason"] == "no_model"


def test_a_released_model_reports_its_confidence():
    meta = {
        "released": True, "external_phone": {"auc": 0.8},
        "model": {"features": ["f0_tremor_pct"], "log": ["f0_tremor_pct"], "mean": [0.0], "scale": [1.0], "coef": [2.0], "intercept": 0.0, "calibration": [1.0, 0.0]},
    }  # fmt: skip
    strong = scoring.research_signal(measure(vowel(pitch=0.04)), meta)
    assert strong["probability"] > 0.9 and strong["confidence"] == "high"
    noisy = measure(vowel(pitch=0.04, noise=0.06))
    assert scoring.quality(noisy)["level"] == "fair" and scoring.research_signal(noisy, meta)["confidence"] == "low"


# ---------------------------------------------------------------------------------- real voices

HEALTHY = Path.home() / ".cache" / "smart-glove-voice" / "voiced"


@pytest.mark.skipif(not HEALTHY.is_dir(), reason="run train.py once to download the recordings")
def test_healthy_people_on_real_phones_are_not_alarmed():
    scores, refused = [], 0
    for path in sorted(HEALTHY.glob("*.wav")):
        try:
            scores.append(scoring.index(measure(decode(path.read_bytes()))))
        except RecordingError:
            refused += 1
    assert len(scores) >= 50 and refused <= 2
    assert np.mean(np.array(scores) > scoring.USUAL_MAX) <= 0.07 and max(scores) <= scoring.RAISED_MAX
