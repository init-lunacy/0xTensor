"""Local arithmetic and deterministic verification worker."""

import json
import pathlib
import re
import subprocess
import sys
import threading

ROOT = pathlib.Path(__file__).resolve().parents[1]
WORKER = ROOT / "app/math_worker.py"
SLOT = threading.BoundedSemaphore(1)


def compute(kind, code):
    if (
        kind not in ("python", "symbolic")
        or not isinstance(code, str)
        or len(code) > 1800
    ):
        raise ValueError("Invalid calculation")
    if not SLOT.acquire(timeout=1):
        raise ValueError("The math worker is busy")
    try:
        proc = subprocess.run(
            [sys.executable, "-I", "-B", "-S", str(WORKER)],
            input=json.dumps([kind, code]),
            text=True,
            env={"LANG": "en_US.UTF-8", "PYTHONNOUSERSITE": "1"},
            cwd="/",
            capture_output=True,
            check=False,
            timeout=5,
        )
        result = json.loads(proc.stdout)
        if proc.returncode != 0 or not result.get("ok"):
            raise ValueError("Unsupported or excessive calculation")
        return result["value"]
    except (subprocess.TimeoutExpired, OSError, KeyError) as err:
        raise ValueError("Calculation unavailable") from err
    finally:
        SLOT.release()


def policy(body, query, mode):
    """Expose extra math tools only for relevant local text requests."""
    if mode != "local" or not isinstance(body["messages"][-1]["content"], str):
        return None, False
    q = query.casefold()
    if re.search(
        r"\b(?:no tools?|without (?:using )?(?:tools?|python|sympy)|do not (?:use|run)|don't (?:use|run)|mental math)\b",
        q,
    ):
        return None, False
    if re.search(
        r"\b(?:sympy|differentiate|derivative|factorize|symbolic(?:ally)?|polynomial|quadratic)\b",
        q,
    ) or (
        re.search(r"\b(?:solve|expand|factor|simplify)\b", q)
        and re.search(r"[xyz]\s*[*+^=/\-]|\d[xyz]\b", q)
    ):
        return "symbolic", bool(
            re.search(
                r"\b(?:use|using|with) sympy\b|^\s*(?:solve|factor|differentiate|expand|simplify)\b",
                q,
            )
            and re.search(r"[\d=*^]", q)
        )
    explicit = bool(
        re.search(r"\b(?:use|using|run|execute|with) (?:local )?python\b", q)
    )
    count = bool(
        re.search(r"\b(?:how many|count|number of|probability|odds)\b", q)
        and re.search(
            r"\b(?:arrang\w*|orders?|digits?|cards?|toss\w*|dice|roll\w*|permut\w*|divisible|integers?|strings?|draw\w*|combinations?|ways|tickets?|without replacement|adjacent)\b",
            q,
        )
    )
    trace = bool("python" in q and re.search(r"\b(?:trace|print|prints|output)\b", q))
    # Small finite order problems can be checked by enumeration.
    if (
        len(q) <= 550
        and re.search(r"\b(?:order|sequence|arrange|slots?|seats?|positions?)\b", q)
        and re.search(
            r"\b(?:immediately|consecutive|left of|right of|next to|before|after)\b", q
        )
        and re.search(r"\b(?:first|last|second|third|exactly|each|once)\b", q)
        and re.search(r"\b(?:return|give|find|what|which|only)\b", q)
    ):
        count = True
    if (
        len(q) <= 550
        and re.search(r"\b(?:only|just)\b", q)
        and re.search(r"\b(?:smallest|largest|least|greatest)\b", q)
        and re.search(r"\b(?:remainder|divisible|congruent)\b", q)
    ):
        count = True
    if explicit or trace or count:
        force = (explicit or trace or (count and len(q) < 800)) and not re.search(
            r"\b(?:tutorial|teach|write (?:a |some )?(?:program|code|function)|explain how to)\b",
            q,
        )
        return "python", force
    return None, False


def budget(body, query, effort, mode, tool):
    fixed = {"none": 0, "low": 2048, "high": 8192, "xhigh": 12288}[effort]
    if (
        body.get("reasoning_effort")
        or effort == "none"
        or mode != "local"
        or not isinstance(body["messages"][-1]["content"], str)
    ):
        return fixed
    if effort == "low":
        return 768 if len(query) < 220 else 1536
    if len(query) > 700 or re.search(
        r"\b(prove|proof|derive|debug|complexity|algorithm|optimi[sz]e|in depth)\b",
        query,
        re.IGNORECASE,
    ):
        return 8192
    if tool:
        return 3072
    if len(query) < 320 and query.count("?") < 2:
        return 4096
    return fixed


def method(query):
    """Suggest a calculation strategy without deriving the answer."""
    q = query.casefold()
    if re.search(r"\b(?:trace|print(?:ed)?|output of)\b", q) and "python" in q:
        return "Run the supplied arithmetic snippet faithfully, preserving aliases."
    if re.search(r"\b(?:paths?|routes?|grid|lattice)\b", q) and re.search(
        r"\b(?:grid|lattice|right|east|north|up)\b", q
    ):
        return (
            "For grid counts use iterative dynamic programming in a dict keyed by coordinates. "
            "Use dp.get((x,y),0) for missing neighbors. Initialize the start, skip blocked cells. No recursion."
        )
    if re.search(r"\b(?:probability|odds)\b", q):
        return (
            "Enumerate equally likely outcomes with combinations or product when small. "
            "Filter by the given condition first. Use Fraction(favorable, eligible)."
        )
    if re.search(
        r"\b(?:permut\w*|orders?|arrang\w*|positions?|seats?|slots?|adjacent|sequence)\b",
        q,
    ):
        return (
            "For small order problems use permutations of a string and p.index for each constraint. "
            "Use ''.join(p) for a sequence. Count every match when asked how many."
        )
    return ""
