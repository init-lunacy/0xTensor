"""Translate dictionary iteration in generated calculations for the restricted worker."""

import ast


def worker_source(source: str) -> str:
    """Only lower for ... in NAME.items() into a bounded comprehension.

    The original compute worker still interprets the resulting AST in isolation.
    Its .get method enforces a real dictionary. Never execute any input here.
    """
    if not isinstance(source, str) or not 0 < len(source) <= 1800 or ".items" not in source:
        return source
    try:
        tree = ast.parse(source.strip())
        nodes = list(ast.walk(tree))
        if len(nodes) > 400 or any(isinstance(n, ast.Name) and n.id == "studioKey" for n in nodes):
            return source
        changed = False
        for loop in nodes:
            if not isinstance(loop, (ast.For, ast.comprehension)):
                continue
            call = loop.iter
            if not (
                isinstance(call, ast.Call)
                and not call.args
                and not call.keywords
                and isinstance(call.func, ast.Attribute)
                and call.func.attr == "items"
                and isinstance(call.func.value, ast.Name)
            ):
                continue
            name = call.func.value.id
            # Avoid taking a snapshot of a dictionary being updated during iteration.
            if any(
                isinstance(n, ast.Subscript)
                and isinstance(n.ctx, ast.Store)
                and isinstance(n.value, ast.Name)
                and n.value.id == name
                for n in ast.walk(loop)
            ):
                continue
            pair = ast.parse(
                "[(studioKey, data.get(studioKey)) for studioKey in data]", mode="eval"
            )
            for ref in ast.walk(pair):
                if isinstance(ref, ast.Name) and ref.id == "data":
                    ref.id = name
            loop.iter = pair.body
            changed = True
        if not changed or sum(1 for _ in ast.walk(tree)) > 400:
            return source
        updated = ast.unparse(tree)
        return updated if len(updated) <= 1800 else source
    except (SyntaxError, ValueError, RecursionError, OverflowError):
        return source
