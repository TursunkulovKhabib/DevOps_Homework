import json
from datetime import UTC, datetime
from pathlib import Path

from flask import Flask, request

app = Flask(__name__)
SERVICE = "devops-demo"
VERSION = Path(__file__).with_name("VERSION").read_text(encoding="utf-8").strip()


@app.get("/")
def index():
    return {"service": SERVICE, "version": VERSION}


@app.get("/health")
def health():
    return {"status": "ok"}


@app.after_request
def log_request(response):
    print(
        json.dumps(
            {
                "time": datetime.now(UTC).isoformat(),
                "method": request.method,
                "path": request.path,
                "status": response.status_code,
            },
            ensure_ascii=False,
        ),
        flush=True,
    )
    return response
