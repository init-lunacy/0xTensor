"""Measure one local, synthetic router request in an isolated screening process."""

import math
import subprocess
from contextlib import contextmanager
from time import monotonic
from unittest.mock import patch


def counters(before, after, calls):
    """No inference about missing counts, provider restarts or additional traffic."""
    for status in (before, after):
        requests = status["requests"]
        if (
            status["active_requests"]
            or requests["submitted"] != requests["completed"]
            or any(requests[k] for k in ("failed", "timed_out", "cancelled"))
        ):
            raise ValueError("Provider not idle or failed requests")
    if (
        before["instance"]["id"] != after["instance"]["id"]
        or before["identity"] != after["identity"]
        or not 1 <= calls <= 5
        or after["requests"]["completed"] - before["requests"]["completed"] != calls
    ):
        raise ValueError("Unmatched provider or calls")

    result = {}
    for section, fields in (
        ("cache", ("prompt_tokens", "reused_tokens")),
        (
            "metrics",
            (
                "prefill_wall_ms",
                "decode_wall_ms",
                "decode_output_tokens",
                "accepted_draft_tokens",
                "drafted_tokens",
            ),
        ),
        ("scheduler", ("decode_batches",)),
    ):
        for key in fields:
            a, b = before[section][key], after[section][key]
            if not (math.isfinite(b) and 0 <= a <= b):
                raise ValueError("Invalid counter delta")
            result[key] = b - a
    if not (
        0 <= result["reused_tokens"] <= result["prompt_tokens"]
        and 0 < result["decode_batches"] <= result["decode_output_tokens"]
        and result["accepted_draft_tokens"]
        <= min(result["drafted_tokens"], result["decode_output_tokens"])
    ):
        raise ValueError("Impossible prompt or token counts")
    return result


def failure(error):
    if isinstance(error.__cause__, subprocess.TimeoutExpired):
        return "timeout"
    if isinstance(error.__cause__, OSError):
        return "worker unavailable"
    if str(error) == "Unsupported or excessive calculation":
        return "worker rejected"
    if str(error) == "The math worker is busy":
        return "busy"
    return "invalid calculation"


def measure(router, status, case, policy, salt):
    """Single-threaded child only. Do not record messages, tool arguments or generated text."""
    local = router.local
    calls, tools, answer = [], [], []
    first, limited = None, False

    @contextmanager
    def traced(path, body):
        body = dict(body, cache_salt=salt)
        if path == "/v1/chat/completions/count_tokens":
            with local(path, body) as response:
                yield response
            return
        if path != "/v1/chat/completions":
            raise ValueError("Unexpected request")
        eligible = (
            body.get("tool_choice") == "none"
            and body["max_tokens"] == 256
            and body["reasoning_effort"] == "none"
            and body["messages"][-1]["role"] == "tool"
        )
        if eligible and policy == "review":
            body.update(reasoning_effort="low", thinking_token_budget=640, max_tokens=16384)
        phase = "initial" if not calls else ("recovery" if tools[-1]["failure"] else "after success")
        start = monotonic()
        with local(path, body) as response:
            yield response
        calls.append(
            {
                "phase": phase,
                "seconds": monotonic() - start,
                "eligible": eligible,
                "effort": body["reasoning_effort"],
                "budget": body.get("thinking_token_budget"),
            }
        )

    def instrument(fn):
        def run(*args):
            start = monotonic()
            reason = None
            try:
                return fn(*args)
            except Exception as error:
                reason = failure(error)
                raise
            finally:
                tools.append({"seconds": monotonic() - start, "failure": reason})

        return run

    def emit(chunk):
        nonlocal first, limited
        event = chunk.get("activity", "")
        if event.startswith("Output limit"):
            limited = True
        elif event.startswith("Calculation unavailable") and len(tools) < len(calls):
            # Malformed arguments can be rejected before the worker is called.
            tools.append({"seconds": None, "failure": "invalid arguments"})
        for choice in chunk.get("choices", []):
            part = choice.get("delta", {}).get("content")
            if part:
                if first is None:
                    first = monotonic() - begin
                answer.append(part)

    before = status()
    with (
        patch.object(router, "local", traced),
        patch.object(router, "compute", instrument(router.compute)),
        patch.object(router, "calc", instrument(router.calc)),
    ):
        begin = monotonic()
        router.respond(
            {"mode": "local", "messages": [{"role": "user", "content": case["prompt"]}]}, emit
        )
        elapsed = monotonic() - begin
    after = status()
    if len(calls) != len(tools) + 1:
        raise ValueError("Unmatched tool receipt")
    delta = counters(before, after, len(calls))
    actual = "".join(answer).strip().strip("*").strip()
    success = any(not t["failure"] for t in tools)
    return {
        "id": case["id"],
        "seconds": elapsed,
        "first": first,
        "counts": delta,
        "calls": calls,
        "tools": tools,
        "correct": actual == case["expected"] and (success or not case["tool"]) and not limited,
        "limited": limited,
        "empty": not actual,
        "pressure": after["memory_pressure"],
        "thermal": after["thermal_state"],
        "peak": after["memory_actual"]["peak_bytes"],
    }
