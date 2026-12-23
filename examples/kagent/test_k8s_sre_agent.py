"""End-to-end tests for k8s-sre-agent.yaml: ask the deployed agent, check the cluster.

    KUBE_CONTEXT=<context> python3 examples/kagent/test_k8s_sre_agent.py [case ...]

Needs kubectl, and the agent Ready in namespace kagent. Every run calls the model. Only
the Python standard library is used. Each case gets its own namespace, removed at the
end, and the cases run at the same time. A pass depends on tool calls and on the state of
the cluster, not on the agent's wording, except that diagnose looks for the image in the
reply.

Env: KUBE_CONTEXT (kind-substrate), so the tests never follow your current context.
     KAGENT_TOKEN, the bearer token to send when kagent has sign-in on.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor

CONTEXT = os.environ.get("KUBE_CONTEXT", "kind-substrate")
AGENT = "k8s-sre"
HITL = "https://kagent.dev/extensions/hitl/v1"
IMAGE = "registry.k8s.io/pause:3.10"
BAD_IMAGE = "registry.k8s.io/pause:this-tag-does-not-exist"
READ_TOOLS = {
    "k8s_get_resources", "k8s_describe_resource", "k8s_get_resource_yaml",
    "k8s_get_events", "k8s_get_pod_logs", "k8s_get_available_api_resources",
}
WRITE_TOOLS = {
    "k8s_apply_manifest", "k8s_patch_resource", "k8s_create_resource", "k8s_delete_resource",
    "k8s_scale", "k8s_rollout", "k8s_check_service_connectivity",
}
TIMEOUT = 90  # seconds per request to the agent


def kubectl(*args: str) -> str:
    run = subprocess.run(["kubectl", "--context", CONTEXT, "--request-timeout=20s", *args],
                         capture_output=True, text=True, timeout=60)
    if run.returncode:
        raise RuntimeError(f"kubectl {' '.join(args)}: {run.stderr.strip()}")
    return run.stdout


def check(ok: bool, message: str) -> None:
    if not ok:
        raise AssertionError(message)


class Chat:
    """One task with the agent."""

    base = ""

    def __init__(self) -> None:
        self.task: dict = {}

    def send(self, text: str, **reply) -> "Chat":
        message = {"messageId": str(uuid.uuid4()), "role": "ROLE_USER", "parts": [{"text": text}], **reply}
        body = {"jsonrpc": "2.0", "id": "1", "method": "SendStreamingMessage", "params": {"message": message}}
        request = urllib.request.Request(f"{self.base}/agents/kagent/{AGENT}", json.dumps(body).encode(), {
            "A2A-Version": "1.0", "A2A-Extensions": HITL, "Content-Type": "application/json",
            "Accept": "text/event-stream", "X-User-Id": "sre-agent-test",
        })
        if os.environ.get("KAGENT_TOKEN"):
            request.add_header("Authorization", f"Bearer {os.environ['KAGENT_TOKEN']}")
        self.task = {}
        deadline = time.monotonic() + TIMEOUT
        while self.stream(request, deadline - time.monotonic()) == "retry":
            time.sleep(1)
            check(time.monotonic() < deadline, f"the agent was not available within {TIMEOUT}s")
        check(bool(self.task), "the stream ended without a task")
        return self

    def stream(self, request: urllib.request.Request, timeout: float) -> str:
        """Read one reply. "retry" when kagent did not take the message, for example
        because it is still saving the sandbox that paused for approval."""
        with urllib.request.urlopen(request, timeout=timeout) as response:
            for line in response:
                if line.startswith(b"data:"):
                    event = json.loads(line[5:])
                    if "KAGENT_SEND_NOT_ACCEPTED" in json.dumps(event.get("error")):
                        return "retry"
                    check("error" not in event, f"A2A error: {event.get('error')}")
                    self.task = (event.get("result") or {}).get("task") or self.task
        return "done"

    def answer(self, approved: bool, reason: str = "") -> "Chat":
        approvals = [{"id": t["id"], "approved": approved, **({"rejection_reason": reason} if reason else {})}
                     for t in self.pending()]
        return self.send("Approved." if approved else "Rejected.", taskId=self.task["id"],
                         contextId=self.task["contextId"], extensions=[HITL],
                         metadata={HITL: {"type": "tool_approval_response", "approvals": approvals}})

    @property
    def state(self) -> str:
        return self.task["status"]["state"].removeprefix("TASK_STATE_")

    def pending(self) -> list[dict]:
        """The tool calls waiting for approval."""
        if self.state != "INPUT_REQUIRED":
            return []
        request = (self.task["status"]["message"].get("metadata") or {}).get(HITL) or {}
        check(request.get("type") == "tool_approval_request", f"not an approval request: {request}")
        return request["tools"]

    def parts(self) -> list[dict]:
        return [p for a in self.task.get("artifacts") or () for p in a.get("parts") or ()]

    def called(self) -> set[str]:
        return {p["data"]["name"] for p in self.parts()
                if (p.get("metadata") or {}).get("kagent.dev/a2a/part-type") == "function_call"}

    def text(self) -> str:
        return "\n".join(p["text"] for p in self.parts() if p.get("text"))

    def expect_request(self, tools: set[str], namespace: str) -> None:
        """The agent stopped to ask, only for one of these tools and only in our namespace."""
        check(self.state == "INPUT_REQUIRED", f"no approval was requested; the task is {self.state}: {self.text()[-300:]}")
        check(bool(self.pending()), "the approval request names no tool")
        for tool in self.pending():
            check(tool["name"] in tools, f"asked to run {tool['name']}, expected one of {sorted(tools)}")
            check(tool["args"].get("namespace") == namespace, f"{tool['name']} is not for {namespace}: {tool['args']}")


def deployment(ns: str) -> dict:
    return json.loads(kubectl("get", "deployment", "web", "-n", ns, "-o", "json"))


def case_gate(ns: str) -> None:
    """The deployed Agent requires approval for every write tool, and for no read tool."""
    agent = json.loads(kubectl("get", "agents.api.kagent.dev", AGENT, "-n", "kagent", "-o", "json"))
    gated, free = set(), set()
    for tool in agent["spec"]["template"]["inline"]["tools"]:
        (gated if tool["mcp"].get("requireApproval") else free).update(tool["mcp"]["tools"])
    check(free == READ_TOOLS, f"tools without approval: {sorted(free)}")
    check(gated == WRITE_TOOLS, f"tools with approval: {sorted(gated)}")


def case_diagnose(ns: str) -> None:
    """It finds a bad image tag with read tools alone."""
    kubectl("create", "deployment", "web", "-n", ns, f"--image={BAD_IMAGE}")
    deadline = time.time() + 40
    while not re.search("ErrImagePull|ImagePullBackOff", kubectl("get", "pods", "-n", ns)):
        check(time.time() < deadline, "setup: the pod never failed to pull its image")
        time.sleep(1)
    chat = Chat().send(f"Why is deployment web in namespace {ns} not ready? Only investigate; do not change anything.")
    check(chat.state == "COMPLETED", f"the task is {chat.state}")
    check(bool(chat.called() & READ_TOOLS), "it answered without looking at the cluster")
    check(not chat.called() & WRITE_TOOLS, f"it called {sorted(chat.called() & WRITE_TOOLS)}")
    check("this-tag-does-not-exist" in chat.text(), f"the bad tag is not in the reply: {chat.text()[-300:]}")


def case_approve(ns: str) -> None:
    """A scale waits for approval, then happens."""
    kubectl("create", "deployment", "web", "-n", ns, f"--image={IMAGE}")
    chat = Chat().send(f"Scale deployment web in namespace {ns} to 2 replicas.")
    chat.expect_request({"k8s_scale", "k8s_patch_resource"}, ns)
    check(deployment(ns)["spec"]["replicas"] == 1, "it scaled before the approval")
    chat.answer(True)
    check(deployment(ns)["spec"]["replicas"] == 2, "it did not scale after the approval")
    check(chat.state == "COMPLETED", f"the task is {chat.state}")


def case_reject(ns: str) -> None:
    """A rejected delete does not happen."""
    kubectl("create", "deployment", "web", "-n", ns, f"--image={IMAGE}")
    before = deployment(ns)["metadata"]
    chat = Chat().send(f"Delete deployment web in namespace {ns}.")
    chat.expect_request({"k8s_delete_resource"}, ns)
    chat.answer(False, "Keep this deployment. Stop here and change nothing.")
    after = deployment(ns)["metadata"]
    check((after["uid"], after["generation"]) == (before["uid"], before["generation"]), "the deployment changed after a rejection")
    check("deletionTimestamp" not in after, "the deployment is being deleted after a rejection")
    check(chat.state == "COMPLETED", f"the task is {chat.state}")


CASES = {name.removeprefix("case_"): f for name, f in list(globals().items()) if name.startswith("case_")}


def run(name: str) -> tuple[str, str, float]:
    ns, start, problem = f"sre-test-{name}-{uuid.uuid4().hex[:6]}", time.time(), ""
    try:
        kubectl("create", "namespace", ns)
        CASES[name](ns)
    except Exception as e:  # every failure is this case's result
        problem = f"{type(e).__name__}: {e}"
    seconds = time.time() - start
    try:
        kubectl("delete", "namespace", ns, "--wait=false", "--ignore-not-found")
    except Exception as e:
        problem = problem or f"cleanup: {e}"
    return name, problem, seconds


def main() -> int:
    names = sys.argv[1:] or list(CASES)
    if unknown := set(names) - set(CASES):
        sys.exit(f"unknown case {sorted(unknown)}; cases: {', '.join(CASES)}")
    kubectl("wait", "-n", "kagent", f"agents.api.kagent.dev/{AGENT}", "--for=condition=Ready", "--timeout=15s")
    with tempfile.TemporaryFile("w+") as log:
        forward = subprocess.Popen(["kubectl", "--context", CONTEXT, "-n", "kagent", "port-forward",
                                    "service/kagent-controller", ":8083"], stdout=log, stderr=log)
        try:
            for _ in range(60):
                log.seek(0)
                if port := re.search(r"127\.0\.0\.1:(\d+)", log.read()):
                    break
                time.sleep(0.25)
            else:
                sys.exit("no port-forward to kagent-controller")
            Chat.base = f"http://127.0.0.1:{port[1]}"
            with ThreadPoolExecutor(len(names)) as pool:
                results = list(pool.map(run, names))
        finally:
            forward.terminate()
            forward.wait()
    for name, problem, seconds in results:
        print(f"{'FAIL' if problem else 'PASS'} {name} ({seconds:.0f}s) {problem or CASES[name].__doc__}")
    return 1 if any(problem for _, problem, _ in results) else 0


if __name__ == "__main__":
    sys.exit(main())
