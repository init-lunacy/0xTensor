"""Optional guidance for small, self-contained computations on the existing restricted worker."""

import re


def guidance(query: str, kind: str | None, forced: bool) -> str:
    """An empty result leaves Apex untouched. The caller checks Auto, local and single turn."""
    q = query.casefold()
    if len(q) > 600 or kind == "symbolic" or (kind and not forced):
        return ""
    if not re.search(r"\b(?:only|just)\b", q) or re.search(
        r"\b(?:no|without|avoid|skip|never|do not|don't|don’t)\b.{0,30}\b(?:tools?|code|python|computation|scripts?|run|execute|use)\b"
        r"|\b(?:mental|explain|teach|tutorial|prove|proof|justify|derivation|program|function|script|sympy)\b",
        q,
    ):
        return ""
    if re.search(r"\b(?:probability|odds)\b", q) and kind == "python":
        return (
            "Enumerate the equally likely sample space once. Keep only outcomes satisfying "
            "the conditioning event. Return Fraction(number meeting both events, number eligible). "
            "product returns tuples. Join character tuples before testing substrings."
        )
    if (
        re.search(r"\b(?:how many|count|number of)\b", q)
        and re.search(r"\b(?:moves?|walks?|paths?|steps?|routes?)\b", q)
        and re.search(r"\d", q)
    ):
        return (
            "Propagate a dictionary of counts by state, starting with one path at the initial "
            "state. Use a new dictionary each step and .get(key,0). Enforce boundary conditions."
        )
    if kind == "python" and re.search(r"\b(?:distinct|repeat\w*|twice|duplicates?|sorted)\b", q):
        return (
            "For unordered selections enumerate combinations. When repeats are allowed, "
            "enumerate distinct values and assign multiplicities. Avoid large Cartesian products. "
            "Do not import libraries. set, tuple, list, sorted and .count are available."
        )
    if (
        re.search(r"\b(?:times|repeat\w*|each|rounds?|cycles?)\b", q)
        and re.search(
            r"\b(?:swap\w*|moves?|rotate\w*|updates?|replaces?|iterations?|ticks?|transforms?)\b", q
        )
        and re.search(r"\d", q)
    ):
        return (
            "Simulate the requested number of iterations in a short loop. Respect operation "
            "order and simultaneous updates. Lists support .pop and .append. Indexing starts "
            "at zero. Join characters for a single string result."
        )
    return ""


def repair_hint(code: object) -> str:
    """Return supported alternatives, without evaluating or echoing model-generated code."""
    text = code if isinstance(code, str) else ""
    hints = []
    if re.search(r"\.(?:keys|values|items)\s*\(|\b(?:Counter|defaultdict)\b", text):
        hints.append(
            "Only .get is available on dictionaries. Use for k in d and read d[k], "
            "or use a fixed-size list of counts indexed by state. No .items(), .keys() or .values()."
        )
    if "combinations_with_replacement" in text or "product(" in text:
        hints.append(
            "The worker supports combinations, not combinations_with_replacement. "
            "For multisets of size k from n symbols use combinations(range(n+k-1), k) "
            "and subtract each position index from its selected index. "
            "Avoid product if it would enumerate over 30000 rows."
        )
    if re.search(r"\b(?:def|lambda|while|import)\b", text):
        hints.append(
            "Replace imports, custom functions, lambdas and while with built-in operations and for loops."
        )
    if not hints:
        hints.append(
            "Simplify the calculation using bounded for loops and lists. "
            "Available methods are .get on dicts, .index, .count, .append, .pop and string .join. "
            "Use only documented built-ins. Avoid nested containers and very large products."
        )
    return "No result. Correct the calculation once. " + " ".join(hints)
