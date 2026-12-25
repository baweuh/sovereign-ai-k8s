import asyncio
import codecs
import contextlib
import json
import logging
import os
import time
import uuid
from contextlib import asynccontextmanager
from typing import Any

import httpx
import psycopg
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, Response, StreamingResponse
from psycopg import conninfo

logging.basicConfig(level=logging.INFO, format="%(message)s")
logger = logging.getLogger("llm-proxy")

MODEL_ALIAS = os.getenv("MODEL_ALIAS", "local-coder")
UPSTREAM_URL = os.getenv(
    "UPSTREAM_URL", "http://llama-svc.llm-core.svc.cluster.local:8000"
).rstrip("/")
MAX_TOKENS = int(os.getenv("MAX_TOKENS", "512"))
REQUEST_TIMEOUT = float(os.getenv("REQUEST_TIMEOUT_SECONDS", "180"))
DATABASE_CONNINFO = conninfo.make_conninfo(
    host=os.environ["POSTGRES_HOST"],
    port=int(os.getenv("POSTGRES_PORT", "5432")),
    user=os.environ["POSTGRES_USER"],
    password=os.environ["POSTGRES_PASSWORD"],
    dbname=os.environ["POSTGRES_DB"],
    connect_timeout=3,
)

database_ready = False


async def wait_for_database() -> None:
    global database_ready
    while True:
        try:
            async with await psycopg.AsyncConnection.connect(
                DATABASE_CONNINFO, autocommit=True
            ) as connection:
                await connection.execute("SELECT 1")
            database_ready = True
            logger.info(json.dumps({"event": "database_ready"}))
            return
        except psycopg.Error as error:
            logger.warning(
                json.dumps(
                    {
                        "event": "database_retry",
                        "error_type": type(error).__name__,
                    }
                )
            )
            await asyncio.sleep(2)


@asynccontextmanager
async def lifespan(_: FastAPI):
    task = asyncio.create_task(wait_for_database())
    yield
    task.cancel()
    with contextlib.suppress(asyncio.CancelledError):
        await task


app = FastAPI(
    title="Sovereign AI LLM Proxy",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
    lifespan=lifespan,
)


def api_error(status_code: int, message: str, error_type: str) -> JSONResponse:
    return JSONResponse(
        status_code=status_code,
        content={
            "error": {
                "message": message,
                "type": error_type,
                "code": status_code,
            }
        },
    )


def extract_usage(payload: dict[str, Any]) -> dict[str, Any]:
    usage = payload.get("usage")
    return usage if isinstance(usage, dict) else {}


async def record_call(
    request_id: str,
    model: str,
    status_code: int,
    started_at: float,
    usage: dict[str, Any] | None = None,
    error: str | None = None,
) -> None:
    usage = usage or {}
    latency_ms = round((time.monotonic() - started_at) * 1000)
    log_entry = {
        "event": "inference_request",
        "request_id": request_id,
        "model": model,
        "status_code": status_code,
        "latency_ms": latency_ms,
        "prompt_tokens": usage.get("prompt_tokens"),
        "completion_tokens": usage.get("completion_tokens"),
    }
    if error:
        log_entry["error_type"] = error
    logger.info(json.dumps(log_entry))

    try:
        async with await psycopg.AsyncConnection.connect(
            DATABASE_CONNINFO, autocommit=True
        ) as connection:
            await connection.execute(
                """
                INSERT INTO llm_calls (
                    model, latency_ms, status_code, prompt_tokens, completion_tokens
                ) VALUES (%s, %s, %s, %s, %s)
                """,
                (
                    model,
                    latency_ms,
                    status_code,
                    usage.get("prompt_tokens"),
                    usage.get("completion_tokens"),
                ),
            )
    except psycopg.Error as database_error:
        logger.error(
            json.dumps(
                {
                    "event": "request_log_failed",
                    "request_id": request_id,
                    "error_type": type(database_error).__name__,
                }
            )
        )


@app.get("/health/live")
async def live() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/health/ready")
async def ready() -> JSONResponse:
    database_status = "ok" if database_ready else "initializing"
    llama_status = "ok"

    if database_ready:
        try:
            async with await psycopg.AsyncConnection.connect(
                DATABASE_CONNINFO, autocommit=True
            ) as connection:
                await connection.execute("SELECT 1")
        except psycopg.Error:
            database_status = "unavailable"

    try:
        async with httpx.AsyncClient(timeout=3) as client:
            response = await client.get(f"{UPSTREAM_URL}/health")
            if response.status_code != 200:
                llama_status = "unavailable"
    except httpx.HTTPError:
        llama_status = "unavailable"

    status_code = 200 if database_status == llama_status == "ok" else 503
    return JSONResponse(
        status_code=status_code,
        content={
            "status": "ready" if status_code == 200 else "not_ready",
            "database": database_status,
            "llama": llama_status,
        },
    )


@app.get("/v1/models")
async def models() -> JSONResponse:
    return JSONResponse(
        {
            "object": "list",
            "data": [
                {
                    "id": MODEL_ALIAS,
                    "object": "model",
                    "created": 0,
                    "owned_by": "local",
                }
            ],
        }
    )


@app.post("/v1/chat/completions")
@app.post("/v1/completions")
async def completions(request: Request) -> Response:
    request_id = uuid.uuid4().hex
    started_at = time.monotonic()
    endpoint = request.url.path

    try:
        payload = await request.json()
    except json.JSONDecodeError:
        return api_error(400, "Request body must be valid JSON", "invalid_request_error")

    if not isinstance(payload, dict):
        return api_error(400, "Request body must be a JSON object", "invalid_request_error")

    model = payload.get("model", MODEL_ALIAS)
    if model != MODEL_ALIAS:
        return api_error(404, f"Unknown model: {model}", "invalid_request_error")
    payload["model"] = MODEL_ALIAS

    requested_tokens = payload.get("max_tokens", MAX_TOKENS)
    if (
        isinstance(requested_tokens, bool)
        or not isinstance(requested_tokens, int)
        or requested_tokens < 1
    ):
        return api_error(400, "max_tokens must be a positive integer", "invalid_request_error")
    payload["max_tokens"] = min(requested_tokens, MAX_TOKENS)

    streaming = payload.get("stream", False) is True
    if streaming:
        stream_options = payload.setdefault("stream_options", {})
        if not isinstance(stream_options, dict):
            return api_error(400, "stream_options must be an object", "invalid_request_error")
        stream_options["include_usage"] = True

    timeout = httpx.Timeout(REQUEST_TIMEOUT, connect=5)
    client = httpx.AsyncClient(timeout=timeout)
    try:
        upstream_request = client.build_request(
            "POST",
            f"{UPSTREAM_URL}{endpoint}",
            json=payload,
            headers={"X-Request-ID": request_id},
        )
        upstream = await client.send(upstream_request, stream=True)
    except httpx.HTTPError as error:
        await client.aclose()
        error_type = type(error).__name__
        await record_call(request_id, model, 502, started_at, error=error_type)
        return api_error(502, "The local inference server is unavailable", "upstream_error")

    if not streaming:
        try:
            content = await upstream.aread()
        except httpx.HTTPError as error:
            await upstream.aclose()
            await client.aclose()
            error_type = type(error).__name__
            await record_call(request_id, model, 502, started_at, error=error_type)
            return api_error(502, "The local inference response failed", "upstream_error")

        try:
            usage = extract_usage(json.loads(content))
        except (json.JSONDecodeError, UnicodeDecodeError):
            usage = {}
        await upstream.aclose()
        await client.aclose()
        await record_call(request_id, model, upstream.status_code, started_at, usage)
        return Response(
            content=content,
            status_code=upstream.status_code,
            media_type=upstream.headers.get("content-type", "application/json"),
            headers={"X-Request-ID": request_id, "Cache-Control": "no-cache"},
        )

    async def response_body():
        usage: dict[str, Any] = {}
        error_type = None
        decoder = codecs.getincrementaldecoder("utf-8")()
        sse_buffer = ""
        try:
            async for chunk in upstream.aiter_raw():
                yield chunk
                sse_buffer += decoder.decode(chunk)
                while "\n" in sse_buffer:
                    line, sse_buffer = sse_buffer.split("\n", 1)
                    if not line.startswith("data:"):
                        continue
                    data = line.removeprefix("data:").strip()
                    if data == "[DONE]":
                        continue
                    try:
                        usage = extract_usage(json.loads(data)) or usage
                    except json.JSONDecodeError:
                        continue
        except httpx.HTTPError as error:
            error_type = type(error).__name__
            logger.error(
                json.dumps(
                    {
                        "event": "upstream_stream_error",
                        "request_id": request_id,
                        "error_type": error_type,
                    }
                )
            )
        finally:
            await upstream.aclose()
            await client.aclose()
            await record_call(
                request_id,
                model,
                upstream.status_code,
                started_at,
                usage,
                error_type,
            )

    return StreamingResponse(
        response_body(),
        status_code=upstream.status_code,
        media_type=upstream.headers.get("content-type", "text/event-stream"),
        headers={
            "X-Request-ID": request_id,
            "Cache-Control": "no-cache",
            "X-Accel-Buffering": "no",
        },
    )
