"""Optional local, first-turn shortcuts and independent calculation checks."""

import ast
import re
from decimal import Decimal, Inexact, localcontext

from verify import compute


def trace_source(query):
    """Only accept unambiguous requests to print the literal supplied program."""
    intro, _, source = query.strip().partition("\n")
    if (
        not source
        or len(source) > 1300
        or not re.fullmatch(
            r"(?:please )?(?:trace (?:this |the following )?python(?: code)?|what does (?:this |the following )?python(?: code)? print)[.?: ]+"
            r"(?:answer|reply|give|return|output)(?: with)? (?:just|only) (?:the )?(?:printed |resulting )?(?:value|number|integer|list|output|string)[.: ]*",
            intro,
            re.IGNORECASE,
        )
    ):
        return
    source = source.strip()
    fence = re.fullmatch(
        r"```(?:py|python)?[ \t]*\n(.*)\n```", source, re.DOTALL | re.IGNORECASE
    )
    if fence:
        source = fence[1]
    try:
        tree = ast.parse(source)
        end = tree.body[-1]
    except (SyntaxError, ValueError, IndexError, RecursionError):
        return
    if not (
        isinstance(end, ast.Expr)
        and isinstance(end.value, ast.Call)
        and isinstance(end.value.func, ast.Name)
        and end.value.func.id == "print"
        and len(end.value.args) == 1
        and not end.value.keywords
    ):
        return
    # Keep to the common semantics of Python and the restricted worker.
    nodes = list(ast.walk(tree))
    if any(isinstance(v, ast.GeneratorExp) for v in nodes):
        # The worker materializes generators. Permit only direct consumption by a reducer.
        consumers = {
            n.args[0]
            for n in nodes
            if isinstance(n, ast.Call)
            and isinstance(n.func, ast.Name)
            and n.func.id in ("sum", "min", "max", "all", "any")
            and len(n.args) == 1
        }
        if any(isinstance(v, ast.GeneratorExp) and v not in consumers for v in nodes):
            return
        if any(isinstance(v, ast.Attribute) for v in nodes):
            return
    if len(nodes) > 230 or "#" in source:
        return
    methods = {v.func for v in nodes if isinstance(v, ast.Call)}
    for n in nodes:
        if isinstance(n, ast.Attribute) and n not in methods:
            return
        if isinstance(
            n,
            (
                ast.Import,
                ast.ImportFrom,
                ast.Lambda,
                ast.Set,
                ast.SetComp,
                ast.While,
                ast.FunctionDef,
                ast.Break,
                ast.Continue,
                ast.AugAssign,
                ast.NamedExpr,
                ast.JoinedStr,
                ast.AsyncFor,
                ast.Try,
                ast.With,
                ast.ClassDef,
                ast.Assert,
                ast.Delete,
            ),
        ):
            return
        if isinstance(n, ast.Call) and n is not end.value:
            if isinstance(n.func, ast.Attribute):
                if n.func.attr not in ("append", "pop", "index", "count", "get"):
                    return
            elif not isinstance(n.func, ast.Name) or n.func.id not in (
                "range",
                "sum",
                "all",
                "any",
                "len",
                "min",
                "max",
                "abs",
                "sorted",
            ):
                return
        if isinstance(n, ast.Name) and (
            n.id.startswith("_") or (n.id == "print" and n is not end.value.func)
        ):
            return
        if isinstance(n, ast.Constant) and type(n.value) not in (int, str, bool):
            return
    return source


def checked_trace(source):
    try:
        val = compute("python", source)
        if len(val) <= 200 and re.fullmatch(r"[a-zA-Z0-9 .,+_\[\]-]+", val):
            return val
    except (ValueError, ArithmeticError):
        pass
    return None


def integer_request(query, calc):
    # Explicit operations and plain integer output only. Never infer a formula from prose.
    match = re.fullmatch(
        r"(?:please )?(?:use (?:the )?(?:calculator|calculate) to (?:evaluate|compute|calculate)|calculate|evaluate|compute|what is)\s+"
        r"([0-9()+*./ \t-]{1,150}?)\s*[.?]\s*(?:give|return|reply|output|answer)(?: with)? (?:only|just) (?:the |an )?integer(?: without (?:commas|separators))?\.?",
        query.strip(),
        re.IGNORECASE,
    )
    if not match:
        return
    expr = match[1].strip()
    if not re.search(r"[+*/-]", expr) or "//" in expr:
        return
    try:
        with localcontext() as ctx:
            ctx.traps[Inexact] = True
            value = Decimal(calc(expr))
            if (
                value.is_finite()
                and value == value.to_integral_value()
                and abs(value) < 10**36
            ):
                return expr, str(int(value))
    except (ValueError, ArithmeticError, SyntaxError, RecursionError):
        pass


def factual(query):
    q = query.strip().casefold()
    return (
        len(q) < 200
        and not re.search(
            r"[\d=+*/]|\b(?:why|how|prove|compare|solve|debug|calculate|python|before|after|except|earlier|later|swap|swaps|trade|exchange|given|if|assume|without|logic|must|should|latest|today|current|recent|internet|browse|tools?|calculator|sympy|not|risk|legal|medicine|medical|medication|treatment|diagnosis|health|safety|safe|safer|dose|tax|taxes|law|emergency|financial|price|symptoms?|investment|security|strategy)\b",
            q,
        )
        and re.match(
            r"^(?:who|which|what|where|name|identify|translate|define|in which)\b", q
        )
        and re.search(r"\b(?:just|only)\b", q)
    )


def shortcut(query, kind, force, calc):
    """Use only an explicit integer calculation or an entire literal trace request."""
    literal = integer_request(query, calc)
    if literal:
        expr, val = literal
        return f"Calculator · {expr} = {val}", val
    if kind == "python" and force:
        source = trace_source(query)
        if source:
            val = checked_trace(source)
            if val is not None:
                return "Python · " + val[:110], val
    return None
