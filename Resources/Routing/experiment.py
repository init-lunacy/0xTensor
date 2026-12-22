"""Request-local Studio controls. No mutable routing state is shared across threads."""

from contextvars import ContextVar
from time import monotonic

ROUTES = ("apex", "finite", "repair", "greedy")
greedy = ContextVar("greedy", default=False)


class Meter:
    def __init__(self, body, default, concise, allowance=100):
        seed = body.get("studio_seed")
        self.measuring = body.get("mode") == "local" and type(seed) is int and 0 <= seed < 2**32
        self.route = body.get("studio_route", default) if self.measuring else default
        self.concise = body.get("studio_concise", concise) if self.measuring else concise
        if self.route not in ROUTES or type(self.concise) is not bool:
            raise ValueError("Unsupported Studio settings.")
        self.allowance = body.get("studio_allowance", allowance) if self.measuring else allowance
        if type(self.allowance) is not int or self.allowance not in (50, 100, 150):
            raise ValueError("Invalid reasoning allowance.")
        # Observation reports production defaults without changing policy or sampling.
        self.measuring = self.measuring or (body.get("mode") == "local" and body.get("studio_observe") is True)
        self.previous = None
        self.data = {
            "allowance": self.allowance,
            "appliedBudgets": 0,
            "forwardedTokens": 0,
            "deltas": 0,
            "policy": self.route,
            "concise": self.concise,
            "calls": 0,
            "toolSeconds": 0.0,
            "engineSeconds": 0.0,
            "guided": False,
            "shortcut": False,
        }
        self.start = monotonic()

    def budget(self, standard, standalone, query):
        applies = self.concise and standalone and len(query) <= 500
        scaled = min(12288, standard * self.allowance // 100)
        result = min(scaled, 1536) if applies else scaled
        self.data["limit"] = result
        return result

    def forwarding(self, request):
        if self.measuring and request.get("thinking_token_budget"):
            self.data["appliedBudgets"] += 1
            self.data["forwardedTokens"] += request["thinking_token_budget"]
        self.previous = None

    def event(self, chunk):
        if not self.measuring:
            return
        if chunk.get("choices"):
            delta = chunk["choices"][0].get("delta") or {}
            now = monotonic()
            if delta.get("content") or delta.get("reasoning_content") or delta.get("tool_calls"):
                self.data.setdefault("firstDelta", now - self.start)
                self.data["deltas"] += 1
                if self.previous is not None:
                    self.data["longestGap"] = max(self.data.get("longestGap", 0), now - self.previous)
                self.previous = now
            if delta.get("content"):
                self.data.setdefault("firstVisible", now - self.start)
            if delta.get("reasoning_content"):
                self.data.setdefault("firstReasoning", now - self.start)
        usage = chunk.get("usage") or {}
        fields = {
            "input": usage.get("prompt_tokens"),
            "generated": usage.get("completion_tokens"),
            "cached": (usage.get("prompt_tokens_details") or {}).get("cached_tokens"),
            "reasoning": (usage.get("completion_tokens_details") or {}).get("reasoning_tokens"),
        }
        for key, value in fields.items():
            if type(value) is int and value >= 0:
                self.data[key] = self.data.get(key, 0) + value
