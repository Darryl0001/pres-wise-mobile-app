import logging
import os
from contextlib import asynccontextmanager
from datetime import date
from functools import partial
from pathlib import Path
from time import perf_counter

from dotenv import load_dotenv
from fastapi import FastAPI, Request, Response
from fastapi.exception_handlers import http_exception_handler, request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from starlette.exceptions import HTTPException as StarletteHTTPException
from starlette.middleware.base import RequestResponseEndpoint

from .accessory_estimates import estimate_accessories, initialize_accessory_estimates
from .assistant import GroqClient, assistant_router
from .database import DEFAULT_DATABASE, SAMPLE_REFERENCE_DATE, Dataset, initialize
from .defect_estimates import estimate_defects, initialize_defect_estimates
from .evaluation import evaluate
from .listing_language import ListingInterpreter
from .models import EvaluationResult, ListingInput
from .repair_quotes import initialize_repair_quotes, repair_quote_router
from .repair_suggestions import initialize_repair_suggestions, repair_suggestion_router

ENV_FILE = Path(__file__).resolve().parents[1] / ".env"
logger = logging.getLogger("uvicorn.error").getChild("api")


def create_app(database: Path | None = None, *, groq: GroqClient | None = None, dataset: Dataset | None = None) -> FastAPI:
    load_dotenv(ENV_FILE)
    database_path = database or Path(os.getenv("SECOND_LOOK_DATABASE", str(DEFAULT_DATABASE)))
    if dataset is None:
        dataset = "sample" if os.getenv("SECOND_LOOK_DATASET", "collected").lower() == "sample" else "collected"

    def reference_date() -> date:
        return SAMPLE_REFERENCE_DATE if dataset == "sample" else date.today()
    groq_client = groq or GroqClient()
    estimate = partial(estimate_defects, database_path, groq_client)
    estimate_items = partial(estimate_accessories, database_path, groq_client)
    interpreter = ListingInterpreter(groq_client)

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        initialize(database_path, include_collected=dataset == "collected")
        initialize_repair_quotes(database_path)
        initialize_repair_suggestions(database_path)
        initialize_defect_estimates(database_path)
        initialize_accessory_estimates(database_path)
        with groq_client.connection_pool():
            yield

    app = FastAPI(title="Second Look API", version="0.1.0", lifespan=lifespan)
    app.add_middleware(
        CORSMiddleware,
        allow_origin_regex=r"https?://(localhost|127\.0\.0\.1)(:[0-9]+)?",
        allow_methods=["GET", "POST"],
        allow_headers=["Content-Type"],
    )

    @app.exception_handler(StarletteHTTPException)
    async def http_error(request: Request, error: StarletteHTTPException) -> Response:
        request.state.error_text = error.detail
        return await http_exception_handler(request, error)

    @app.exception_handler(RequestValidationError)
    async def validation_error(request: Request, error: RequestValidationError) -> Response:
        details = []
        for issue in error.errors()[:5]:
            location = issue["loc"]
            # An extra field name comes from the request, not the schema.
            if issue["type"] == "extra_forbidden":
                location = location[:-1]
            field = ".".join(map(str, location))
            details.append(f"{field}: {issue['msg']}")
        request.state.error_text = " | ".join(details)
        return await request_validation_exception_handler(request, error)

    @app.middleware("http")
    async def log_request(request: Request, call_next: RequestResponseEndpoint) -> Response:
        start = perf_counter()
        path = request.scope["path"]
        try:
            response = await call_next(request)
        except Exception as error:
            logger.error(
                "%s %r status=500 elapsed_ms=%.0f type=%s",
                request.method, path, (perf_counter() - start) * 1000, type(error).__name__,
            )
            raise

        status = response.status_code
        elapsed = (perf_counter() - start) * 1000
        if status >= 400:
            log_error = logger.error if status >= 500 else logger.warning
            detail = getattr(request.state, "error_text", "Request failed")
            log_error(
                "%s %r status=%d elapsed_ms=%.0f error=%r",
                request.method, path, status, elapsed, detail,
            )
        else:
            logger.info("%s %r status=%d elapsed_ms=%.0f", request.method, path, status, elapsed)
        return response

    @app.get("/health")
    def health() -> dict[str, str]:
        return {"status": "ok"}

    @app.post("/v1/evaluations", response_model=EvaluationResult)
    def compare(listing: ListingInput) -> EvaluationResult:
        return evaluate(
            listing, database_path, reference_date(), dataset=dataset,
            estimate_defects=estimate, estimate_accessories=estimate_items,
            interpret_listing=interpreter.interpret,
        )

    app.include_router(assistant_router(
        database_path, groq_client, estimate_defects=partial(estimate, generate=False),
        estimate_accessories=partial(estimate_items, generate=False),
        interpreter=interpreter,
        dataset=dataset,
        reference_date=reference_date,
    ))
    app.include_router(repair_quote_router(database_path, dataset=dataset, reference_date=reference_date))
    app.include_router(repair_suggestion_router(database_path, groq_client))
    return app


app = create_app()
