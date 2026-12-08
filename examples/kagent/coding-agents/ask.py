"""Send one request to a kagent agent over A2A and print its reply.

Standard library only. Port-forward the kagent controller first:

    kubectl -n kagent port-forward svc/kagent-controller 8083:8083
    python3 ask.py coding-review 'mode: read-only' 'request: https://github.com/<owner>/<repo>/pull/<n>'

Each argument after the agent name is one line of the message. Progress (the task
state and each tool the agent calls) goes to stderr, the reply to stdout, so
`python3 ask.py ... > reply.md` keeps only the reply. KAGENT_URL overrides the
controller address and AGENT_NAMESPACE the namespace (default kagent). Exits 1 when
the task does not complete.
"""

from __future__ import annotations

import json
import os
import sys
import urllib.request
import uuid

DONE = ("TASK_STATE_COMPLETED", "TASK_STATE_INPUT_REQUIRED")
PART_TYPE_KEYS = ("kagent.dev/a2a/part-type", "kagent_type", "adk_type")


def text_of(parts) -> str:
    return "".join(p["text"] for p in parts or () if isinstance(p.get("text"), str))


def tool_calls(parts) -> list[str]:
    calls = []
    for part in parts or ():
        kinds = {(part.get("metadata") or {}).get(k) for k in PART_TYPE_KEYS}
        if "function_call" in kinds and isinstance(part.get("data"), dict):
            calls.append(str(part["data"].get("name")))
    return calls


def events(response):
    """The JSON-RPC result of each server-sent event."""
    data = []
    for raw in response:
        line = raw.decode().rstrip("\r\n")
        if line.startswith("data:"):
            data.append(line[5:].removeprefix(" "))
        elif not line and data:
            envelope = json.loads("\n".join(data))
            data = []
            if envelope.get("error"):
                sys.exit(f"A2A error: {envelope['error'].get('message')}")
            yield envelope.get("result") or {}


def ask(agent: str, text: str) -> int:
    base = os.environ.get("KAGENT_URL", "http://127.0.0.1:8083")
    namespace = os.environ.get("AGENT_NAMESPACE", "kagent")
    body = {
        "jsonrpc": "2.0",
        "id": str(uuid.uuid4()),
        "method": "SendStreamingMessage",
        "params": {"message": {"messageId": str(uuid.uuid4()), "role": "ROLE_USER", "parts": [{"text": text}]}},
    }
    request = urllib.request.Request(
        f"{base}/agents/{namespace}/{agent}",
        data=json.dumps(body).encode(),
        headers={
            "A2A-Version": "1.0",
            "Content-Type": "application/json",
            "Accept": "text/event-stream",
            "X-User-Id": "ask.py",
        },
    )
    state, status_text, artifacts = None, "", {}

    def merge(artifact: dict, append: bool) -> None:
        # The final Task repeats every artifact already streamed: refresh those only.
        key = artifact.get("artifactId") or str(len(artifacts))
        if key not in artifacts:
            for name in tool_calls(artifact.get("parts")):
                print(f"[tool] {name}", file=sys.stderr)
        artifacts[key] = (artifacts.get(key, "") if append else "") + text_of(artifact.get("parts"))

    # A coding task can take many minutes; the stream stays open until it ends.
    with urllib.request.urlopen(request, timeout=3600) as response:
        for result in events(response):
            task = result.get("task") or {}
            update = result.get("statusUpdate") or result.get("taskStatusUpdate") or {}
            status = update.get("status") or task.get("status")
            if status:
                if status.get("state") and status["state"] != state:
                    state = status["state"]
                    print(f"[{state}]", file=sys.stderr)
                status_text = text_of((status.get("message") or {}).get("parts")) or status_text
            update = result.get("artifactUpdate") or result.get("taskArtifactUpdate") or {}
            if update.get("artifact"):
                merge(update["artifact"], bool(update.get("append")))
            for artifact in task.get("artifacts") or ():
                merge(artifact, False)
    # kagent emits one artifact per event; the last one with text is the reply.
    reply = next((t for t in reversed(artifacts.values()) if t.strip()), status_text)
    print(reply)
    if state not in DONE:
        print(f"task ended in {state}: {status_text}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    sys.exit(ask(sys.argv[1], "\n".join(sys.argv[2:])))
