"""
server.py — 프로젝트 루트에서 `python server.py`로 실행하는 실서비스용 웹 서버.

online_webpage/ 정적 파일(HTML/CSS/JS)을 서빙하면서 /api/status, /api/recognize를
제공한다. round3train/의 자체 학습 Round3(대보표) 체크포인트로 추론하므로
omr_bridge/server.py(AGPL-3.0 homr 기반, 개발자 로컬 전용, 배포 금지 — 그 파일
docstring 참고)와 달리 전시/배포에 그대로 쓸 수 있다.

실행:
    python server.py
    (기본 0.0.0.0:8080 — 같은 네트워크의 폰에서 http://<이 PC의 LAN IP>:8080 으로 접속)
"""

import io
import sys
import tempfile
import time
import uuid
from pathlib import Path

import qrcode
import qrcode.image.svg as qrcode_svg
import torch
from fastapi import FastAPI, File, HTTPException, Query, UploadFile
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from starlette.concurrency import run_in_threadpool
from starlette.middleware.base import BaseHTTPMiddleware

_ROOT = Path(__file__).resolve().parent
_ROUND3 = _ROOT / "round3train"
sys.path.insert(0, str(_ROUND3))

from model import OmrSeq2Seq  # noqa: E402
from dataset import load_tokenizer  # noqa: E402
from inference import run_image  # noqa: E402

from token_to_notes import tokens_to_score  # noqa: E402

CHECKPOINT = _ROUND3 / "checkpoints" / "r15_cropfix_coordconv" / "seq2seq_best.pt"
TOKENIZER = _ROUND3 / "tokenizer258.json"
WEBROOT = _ROOT / "online_webpage"

DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")

# 커스텀 OMR 모델은 검증된 체크포인트가 준비되기 전까지 자리만 비워둔다 — 프런트엔드
# (online_webpage/js/app.js)는 /api/status가 custom:false를 반환하면 "서버 미연결"로
# 표시하고 인식 요청은 샘플로 자동 폴백하므로, 이 상태로도 카메라/촬영/샘플/연주 기능은
# 전부 정상 동작한다. 나중에 검증된 체크포인트 + infer_arch 로직만 채워 넣으면 된다.
_tok2id: dict | None = None
_id2tok: dict | None = None
_model: OmrSeq2Seq | None = None

try:
    _tok2id, _id2tok = load_tokenizer(str(TOKENIZER))
    if not CHECKPOINT.exists():
        raise FileNotFoundError(f"체크포인트 없음: {CHECKPOINT}")
    # TODO(모델 준비되면): 검증된 아키텍처 kwargs(in_ch, embed_dim 등)로 OmrSeq2Seq를
    # 구성하고 state_dict를 로드한다. 체크포인트 shape에서 자동으로 구조를 추론하는
    # 로직(infer_arch_from_state_dict)은 아직 이 리포에 구현되어 있지 않다.
    raise NotImplementedError("커스텀 모델 아키텍처/체크포인트 검증이 아직 준비되지 않았습니다")
except Exception as e:  # noqa: BLE001 — 부팅을 막지 않고 "미연결" 상태로 서빙
    print(f"[server] 커스텀 OMR 모델 미연결 — 카메라/샘플/연주 기능은 정상 동작합니다 ({e})")

app = FastAPI(title="악보의 재정의 — OMR 서버")


# 정적 파일(특히 js 모듈)이 브라우저에 그대로 캐시되면 서버를 업데이트해도 태블릿/폰이
# 예전 버전을 계속 쓰는 문제가 생긴다(전시 준비 중 실제로 겪음) — 매번 재검증하도록 강제.
class NoCacheMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request, call_next):
        response = await call_next(request)
        response.headers["Cache-Control"] = "no-cache"
        return response


app.add_middleware(NoCacheMiddleware)

# 전시 부스 QR "테이크아웃" 흐름용 — 변환 결과를 id로 잠깐 보관해서, 방문자 폰이 QR로
# 같은 결과를 곧바로 열어볼 수 있게 한다. 영속 저장 아님(서버 재시작 시 사라짐, 전시
# 세션 동안만 유지되면 충분).
_SCORES: dict[str, dict] = {}


@app.get("/api/status")
def status():
    return {"andromr": False, "custom": _model is not None}


@app.get("/api/score/{score_id}")
def get_score(score_id: str):
    result = _SCORES.get(score_id)
    if result is None:
        raise HTTPException(404, "해당 악보를 찾을 수 없습니다 (서버가 재시작되었을 수 있어요)")
    return JSONResponse(result)


@app.get("/api/qr")
def qr_code(data: str = Query(..., min_length=1, max_length=2000)):
    img = qrcode.make(data, image_factory=qrcode_svg.SvgPathImage, box_size=10, border=2)
    buf = io.BytesIO()
    img.save(buf)
    return Response(content=buf.getvalue(), media_type="image/svg+xml")


@app.post("/api/recognize")
async def recognize(file: UploadFile = File(...), model: str = Query("custom")):
    if model != "custom":
        raise HTTPException(400, f"지원하지 않는 모델: {model}")
    if _model is None:
        raise HTTPException(503, "커스텀 모델은 아직 준비 중입니다 — 검증된 체크포인트가 연결되면 자동으로 동작합니다")

    suffix = Path(file.filename or "score.jpg").suffix or ".jpg"
    with tempfile.TemporaryDirectory() as tmp:
        img_path = Path(tmp) / f"score{suffix}"
        img_path.write_bytes(await file.read())
        try:
            tokens = await run_in_threadpool(
                run_image, str(img_path), _model, _tok2id, _id2tok, DEVICE
            )
        except Exception as e:
            raise HTTPException(500, f"인식 실패: {e}") from e

    if not tokens:
        raise HTTPException(422, "오선을 찾지 못했습니다 — 다른 사진으로 다시 시도해주세요")

    score = tokens_to_score(tokens)
    now_ms = int(time.time() * 1000)
    result = {
        "id": f"n_{now_ms}_{uuid.uuid4().hex[:5]}",
        "title": Path(file.filename or "새 악보").stem,
        "tempo": 100,
        "timeSignature": score["timeSignature"],
        "createdAt": now_ms,
    }
    if score["bass"]:
        result["staves"] = [
            {"clef": "treble", "notes": score["treble"]},
            {"clef": "bass", "notes": score["bass"]},
        ]
        result["notes"] = score["treble"]
    else:
        result["notes"] = score["treble"]

    _SCORES[result["id"]] = result
    return JSONResponse(result)


# 루트("/")는 항상 작품 소개 카드(landing.html)가 첫 화면이어야 한다 — StaticFiles(html=True)의
# 기본 동작(index.html 서빙)보다 먼저 등록해서 이 라우트가 우선 적용되게 한다.
@app.get("/")
def root():
    return FileResponse(str(WEBROOT / "landing.html"))


# API 라우트를 먼저 등록해야 아래 정적 파일 마운트("/")가 /api/*를 가로채지 않는다.
app.mount("/", StaticFiles(directory=str(WEBROOT), html=True), name="static")


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="0.0.0.0", port=8080)
