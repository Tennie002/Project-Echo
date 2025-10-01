# app/main.py
from fastapi import FastAPI, UploadFile, File, HTTPException, Response
from pydantic import BaseModel
import asyncio, os, time
from prometheus_client import Counter, Histogram, generate_latest, CONTENT_TYPE_LATEST
from .model import DummyModel

app = FastAPI(title="EchoNet Model API", version="0.1.0")

# 控制并发（避免推理过载）：默认同时处理 2 个请求
MAX_CONCURRENCY = int(os.getenv("MAX_CONCURRENCY", "2"))
_sema = asyncio.Semaphore(MAX_CONCURRENCY)

_model = DummyModel()

# --- Metrics ---
PREDICT_REQUESTS = Counter(
    "api_predict_requests_total",
    "Total predict requests",
    ["status"]
)
PREDICT_LATENCY = Histogram(
    "api_predict_latency_seconds",
    "Latency of predict handler in seconds"
)

@app.get("/metrics")
async def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)

class PredictResponse(BaseModel):
    label: str
    latency_ms: int

@app.get("/health")
async def health():
    return {"status": "ok"}

@app.get("/metadata")
async def metadata():
    return {
        "model_name": _model.name,
        "version": "0.1.0",
        "max_concurrency": MAX_CONCURRENCY,
    }

@app.post("/predict", response_model=PredictResponse)
async def predict(file: UploadFile = File(...)):
    start_time = time.perf_counter()
    try:
        if not file.content_type or not file.content_type.startswith("audio/"):
            PREDICT_REQUESTS.labels(status="invalid_content_type").inc()
            raise HTTPException(status_code=400, detail="File must be an audio/* type.")
        data = await file.read()
        if not data:
            PREDICT_REQUESTS.labels(status="empty").inc()
            raise HTTPException(status_code=400, detail="Empty file.")

        async with _sema:
            loop = asyncio.get_event_loop()
            label = await loop.run_in_executor(None, _model.predict, data)
        PREDICT_REQUESTS.labels(status="ok").inc()
        latency_s = time.perf_counter() - start_time
        PREDICT_LATENCY.observe(latency_s)
        latency_ms = int(latency_s * 1000)
        return {"label": label, "latency_ms": latency_ms}
    except HTTPException:
        latency_s = time.perf_counter() - start_time
        PREDICT_LATENCY.observe(latency_s)
        raise


# Friendly root endpoint so hitting "/" doesn't return 404
@app.get("/")
async def root():
    return {
        "message": "EchoNet demo API is running.",
        "try": {
            "docs": "/docs",
            "health": "/health",
            "metadata": "/metadata",
            "predict": "POST /predict (multipart form: file=@sample.wav)",
            "metrics": "/metrics"
        }
    }
