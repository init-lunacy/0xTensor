"""One request per process. Interpret a small Python subset, never compile input."""

import ast
import itertools
import json
import math
import operator
import resource
import sys
from fractions import Fraction
from pathlib import Path

MAX = 30000


class EndIteration(Exception):
    pass


class SkipIteration(Exception):
    pass


class Stop(Exception):
    pass


def require(test):
    if not test:
        raise Stop()


def bounded(x):
    if isinstance(x, int):
        require(x.bit_length() <= 1024)
    if isinstance(x, float):
        require(math.isfinite(x) and abs(x) < 1e200)
    if isinstance(x, Fraction):
        bounded(x.numerator)
        bounded(x.denominator)
    if isinstance(x, (list, tuple, str, range, set, dict)):
        require(len(x) <= MAX)
    return x


class Mini:
    def __init__(self, symbolic=False):
        self.steps = 0
        self.env = {}
        self.sym = symbolic
        self.output = []
        self.parts = 0
        self.funcs = {
            "len": len,
            "sum": sum,
            "min": min,
            "max": max,
            "sorted": sorted,
            "abs": abs,
            "round": round,
            "all": all,
            "any": any,
            "range": range,
            "tuple": tuple,
            "list": list,
            "set": set,
            "dict": dict,
            "enumerate": enumerate,
            "zip": zip,
            "Fraction": Fraction,
            "gcd": math.gcd,
            "sqrt": math.sqrt,
            "comb": math.comb,
            "factorial": math.factorial,
            "permutations": itertools.permutations,
            "combinations": itertools.combinations,
            "product": itertools.product,
        }
        if symbolic:
            sys.path.insert(
                0, str(Path(__file__).resolve().parents[1] / "runtime/math")
            )
            import sympy as sp

            self.env = {x: sp.Symbol(x) for x in "xyz"}
            self.env["pi"] = sp.pi
            self.sp = sp
            self.funcs = {
                k: getattr(sp, k)
                for k in (
                    "sqrt",
                    "sin",
                    "cos",
                    "log",
                    "exp",
                    "factor",
                    "expand",
                    "simplify",
                    "diff",
                    "solve",
                    "Eq",
                    "Rational",
                )
            }

    def push(self, target, x):
        if isinstance(target, ast.Name) and not self.sym:
            require(
                target.id == "_"
                or (
                    not target.id.startswith("_")
                    and target.id not in self.funcs
                    and target.id not in ("map", "int", "str")
                )
            )
            self.env[target.id] = bounded(x)
        elif isinstance(target, ast.Subscript):
            seq = self.read(target.value)
            index = self.read(target.slice)
            if type(seq) is dict:
                keys = index if type(index) is tuple else (index,)
                require(len(keys) <= 8 and all(type(k) in (int, str) for k in keys))
                require(type(x) in (int, float, str, Fraction, bool))
                require(len(seq) < MAX or index in seq)
                seq[index] = bounded(x)
                return
            require(type(seq) == list and type(index) == int)
            require(
                type(x) in (int, float, str, Fraction)
                or (
                    type(x) == list
                    and all(type(t) in (int, float, str, Fraction) for t in x)
                )
            )
            seq[index] = bounded(x)
        elif isinstance(target, (ast.List, ast.Tuple)):
            require(len(target.elts) == len(x))
            for k, v in zip(target.elts, x):
                self.push(k, v)
        else:
            raise Stop()

    @staticmethod
    def convert(name, x):
        require(name in ("str", "int") and type(x) in (int, str, bool, float))
        require(type(x) != str or len(x) <= 320)
        return bounded(str(x) if name == "str" else int(x))

    def call(self, n):
        if isinstance(n.func, ast.Attribute):
            name = n.func.attr
            if isinstance(n.func.value, ast.Name) and n.func.value.id in (
                "math",
                "itertools",
            ):
                require(
                    name
                    in (
                        "comb",
                        "factorial",
                        "sqrt",
                        "gcd",
                        "permutations",
                        "combinations",
                        "product",
                    )
                )
            else:
                require(
                    not self.sym
                    and name in ("index", "count", "append", "pop", "join", "get")
                    and not n.keywords
                )
                v = self.read(n.func.value)
                if name == "get":
                    require(type(v) == dict and 1 <= len(n.args) <= 2)
                    return v.get(*(self.read(t) for t in n.args))
                require(type(v) in (tuple, list, str))
                args = [self.read(t) for t in n.args]
                if name == "join":
                    require(
                        type(v) == str
                        and len(args) == 1
                        and isinstance(args[0], (tuple, list))
                        and len(args[0]) <= 200
                    )
                    require(all(type(a) == str and len(a) <= 64 for a in args[0]))
                    return bounded(v.join(args[0]))
                if name == "append":
                    require(
                        len(args) == 1
                        and len(v) < MAX
                        and type(args[0]) in (int, float, str, Fraction, tuple)
                    )
                    return v.append(args[0])
                if name == "pop":
                    return v.pop(*args)
                return v.index(*args) if name == "index" else v.count(*args)
        else:
            require(isinstance(n.func, ast.Name))
            name = n.func.id
        if not self.sym and name in ("str", "int", "map"):
            require(not n.keywords)
            if name == "map":
                require(len(n.args) == 2 and isinstance(n.args[0], ast.Name))
                fn = n.args[0].id
                items = self.read(n.args[1])
                require(type(items) in (str, list, tuple, range) and len(items) <= MAX)
                return [self.convert(fn, item) for item in items]
            require(len(n.args) == 1)
            return self.convert(name, self.read(n.args[0]))
        require(name in self.funcs)
        args = [self.read(t) for t in n.args]
        kw = {}
        if n.keywords:
            require(
                name == "product"
                and len(n.keywords) == 1
                and n.keywords[0].arg == "repeat"
            )
            kw["repeat"] = self.read(n.keywords[0].value)
            require(1 <= kw["repeat"] <= 10)
        if name in ("factorial", "comb"):
            require(all(type(v) == int and 0 <= v <= 150 for v in args))
        if name in ("permutations", "combinations", "product"):
            require(1 <= len(args) <= 10 and len(args[0]) <= 100)
            if name != "product" and len(args) > 1:
                require(0 <= args[1] <= 12)
            if name == "product":
                require(all(len(x) <= 100 for x in args))
        if name == "round":
            require(len(args) < 2 or abs(args[1]) <= 80)
        if self.sym:
            require(all(not isinstance(v, (str, tuple, list, bool)) for v in args))
            require(all(not isinstance(x, int) or abs(x) < 10**12 for x in args))
            if name == "solve":
                require(len(args) == 2 and args[1] in [self.env[i] for i in "xyz"])
            if name == "diff":
                require(len(args) == 2)
        v = self.funcs[name](*args, **kw)
        if name in ("permutations", "combinations", "product", "zip", "enumerate"):
            v = list(itertools.islice(v, MAX + 1))
        return bounded(v)

    def read(self, n):
        self.steps += 1
        if self.steps % 512 == 0:
            require(
                resource.getrusage(resource.RUSAGE_SELF).ru_maxrss < 192 * 1024 * 1024
            )
        require(self.steps <= 650000)
        if isinstance(n, ast.Constant):
            v = n.value
            if self.sym:
                require(type(v) in (int, float))
                require(abs(v) < 10**12)
                return self.sp.Rational(str(bounded(v)))
            require(type(v) in (int, float, str, bool))
            return bounded(v)
        if isinstance(n, ast.Name):
            return self.env[n.id]
        if isinstance(n, ast.Call):
            return self.call(n)
        if isinstance(n, ast.UnaryOp):
            return bounded(
                {
                    ast.USub: operator.neg,
                    ast.UAdd: operator.pos,
                    ast.Not: operator.not_,
                }[type(n.op)](self.read(n.operand))
            )
        if isinstance(n, ast.BinOp):
            a, b = self.read(n.left), self.read(n.right)
            op = type(n.op)
            if op == ast.Pow:
                if self.sym:
                    require(b.is_Integer and abs(b) <= 20)
                else:
                    require(type(b) == int and abs(b) <= 100)
            if isinstance(a, (list, tuple, str, range, set, dict)) or isinstance(
                b, (list, tuple, str, range, set, dict)
            ):
                require(op in (ast.Add, ast.Mult))
                if op == ast.Mult:
                    seq, c = (a, b) if isinstance(b, int) else (b, a)
                    require(type(c) == int and len(seq) * abs(c) <= MAX)
            return bounded(
                {
                    ast.Add: operator.add,
                    ast.Sub: operator.sub,
                    ast.Mult: operator.mul,
                    ast.Div: operator.truediv,
                    ast.FloorDiv: operator.floordiv,
                    ast.Mod: operator.mod,
                    ast.Pow: operator.pow,
                }[op](a, b)
            )
        require(not self.sym)
        if isinstance(n, ast.Set):
            return bounded({self.read(x) for x in n.elts})
        if isinstance(n, ast.Dict):
            return bounded(
                {self.read(k): self.read(v) for k, v in zip(n.keys, n.values)}
            )
        if isinstance(n, ast.JoinedStr):
            parts = []
            for part in n.values:
                if isinstance(part, ast.FormattedValue):
                    require(part.conversion == -1 and part.format_spec is None)
                    value = self.read(part.value)
                    require(type(value) in (int, float, Fraction, str, bool))
                    parts.append(str(value))
                else:
                    parts.append(self.read(part))
            return bounded("".join(parts))
        if isinstance(n, (ast.List, ast.Tuple)):
            vals = [self.read(t) for t in n.elts]
            return tuple(vals) if isinstance(n, ast.Tuple) else vals
        if isinstance(n, ast.Slice):
            return slice(
                *(self.read(t) if t else None for t in (n.lower, n.upper, n.step))
            )
        if isinstance(n, ast.Subscript):
            return self.read(n.value)[self.read(n.slice)]
        if isinstance(n, ast.Compare):
            a = self.read(n.left)
            for op, t in zip(n.ops, n.comparators):
                b = self.read(t)
                if not {
                    ast.Eq: operator.eq,
                    ast.NotEq: operator.ne,
                    ast.Lt: operator.lt,
                    ast.Gt: operator.gt,
                    ast.LtE: operator.le,
                    ast.GtE: operator.ge,
                    ast.In: lambda x, y: x in y,
                    ast.NotIn: lambda x, y: x not in y,
                }[type(op)](a, b):
                    return False
                a = b
            return True
        if isinstance(n, ast.BoolOp):
            for t in n.values:
                v = self.read(t)
                if bool(v) == isinstance(n.op, ast.Or):
                    break
            return v
        if isinstance(n, ast.IfExp):
            return self.read(n.body if self.read(n.test) else n.orelse)
        if isinstance(n, (ast.ListComp, ast.GeneratorExp, ast.SetComp, ast.DictComp)):
            old = self.env.copy()
            out = []
            cells = 0

            def visit(i):
                if i == len(n.generators):
                    nonlocal cells
                    v = (
                        (self.read(n.key), self.read(n.value))
                        if isinstance(n, ast.DictComp)
                        else self.read(n.elt)
                    )
                    cells += len(v) if isinstance(v, (list, tuple, str)) else 1
                    require(
                        not isinstance(v, (range, dict, set))
                        and len(out) < MAX
                        and cells <= MAX * 5
                    )
                    out.append(v)
                    return
                g = n.generators[i]
                require(not g.is_async)
                for v in self.read(g.iter):
                    self.push(g.target, v)
                    if all(self.read(q) for q in g.ifs):
                        visit(i + 1)

            visit(0)
            self.env = old
            if isinstance(n, ast.DictComp):
                return dict(out)
            if isinstance(n, ast.SetComp):
                return set(out)
            return out
        raise Stop()

    def display(self, x, depth=0):
        # Bound traversal as well as the final string, even for aliased containers.
        require(depth <= 6)
        self.parts += 1
        require(self.parts <= 600)
        if type(x) in (list, tuple, dict, set):
            require(len(x) <= 80)
            left, right = {list: "[]", tuple: "()", dict: "{}", set: "{}"}[type(x)]
            if type(x) is dict:
                pieces = [
                    self.display(k, depth + 1) + ": " + self.display(v, depth + 1)
                    for k, v in x.items()
                ]
            else:
                pieces = [self.display(k, depth + 1) for k in x]
            if type(x) is set and not x:
                return "set()"
            suffix = "," if type(x) is tuple and len(x) == 1 else ""
            return left + ", ".join(pieces) + suffix + right
        require(type(x) in (int, float, bool, Fraction, str, range, type(None)))
        require(type(x) is not str or len(x) <= 1200)
        return repr(x) if depth else str(x)

    def block(self, nodes):
        result = None
        for n in nodes:
            self.steps += 1
            require(self.steps <= 650000)
            if isinstance(n, ast.Assign) and len(n.targets) == 1:
                self.push(n.targets[0], self.read(n.value))
            elif isinstance(n, ast.AugAssign) and isinstance(n.target, ast.Name):
                self.push(n.target, self.read(ast.BinOp(n.target, n.op, n.value)))
            elif isinstance(n, ast.AugAssign) and isinstance(n.target, ast.Subscript):
                # Re-evaluation is safe only for side-effect-free indexes.
                require(
                    all(
                        isinstance(
                            t,
                            (
                                ast.Name,
                                ast.Constant,
                                ast.Tuple,
                                ast.Load,
                                ast.Store,
                                ast.Subscript,
                            ),
                        )
                        for t in ast.walk(n.target)
                    )
                )
                require(type(self.read(n.target)) in (int, float, Fraction))
                require(
                    not any(
                        isinstance(t, ast.Attribute) and t.attr in ("pop", "append")
                        for t in ast.walk(n.value)
                    )
                )
                self.push(n.target, self.read(ast.BinOp(n.target, n.op, n.value)))
            elif isinstance(n, ast.Import):
                # No import is performed. Only the fixed math and itertools
                # functions recognized in call() are available.
                require(
                    all(
                        a.name in ("math", "itertools") and not a.asname
                        for a in n.names
                    )
                )
            elif isinstance(n, ast.ImportFrom):
                # Recognize only names already bound by the interpreter.
                allowed = {
                    "itertools": {"permutations", "combinations", "product"},
                    "math": {"comb", "factorial", "sqrt", "gcd"},
                    "fractions": {"Fraction"},
                }
                require(
                    n.level == 0
                    and all(
                        a.name in allowed[n.module] and not a.asname for a in n.names
                    )
                )
            elif isinstance(n, ast.Expr):
                a = n.value
                if (
                    isinstance(a, ast.Call)
                    and isinstance(a.func, ast.Name)
                    and a.func.id == "print"
                ):
                    require(1 <= len(a.args) <= 10 and not a.keywords)
                    require(len(self.output) < 64)
                    values = [self.read(arg) for arg in a.args]
                    result = " ".join(self.display(v) for v in values)
                    require(len(result) <= 1200)
                    self.output.append(result)
                    continue
                result = self.read(a)
            elif isinstance(n, ast.For) and not n.orelse:
                for x in self.read(n.iter):
                    self.push(n.target, x)
                    try:
                        self.block(n.body)
                    except EndIteration:
                        break
                    except SkipIteration:
                        continue
            elif isinstance(n, ast.Break):
                raise EndIteration()
            elif isinstance(n, ast.Continue):
                raise SkipIteration()
            elif isinstance(n, ast.If):
                self.block(n.body if self.read(n.test) else n.orelse)
            else:
                raise Stop()
        return result


def main():
    resource.setrlimit(resource.RLIMIT_CPU, (3, 4))
    kind, code = json.load(sys.stdin)
    require(
        kind in ("python", "symbolic")
        and isinstance(code, str)
        and 0 < len(code) <= 1800
    )
    sym = kind == "symbolic"
    tree = ast.parse(code.strip(), mode="eval" if sym else "exec")
    require(sum(1 for _ in ast.walk(tree)) <= (65 if sym else 400))
    m = Mini(sym)
    value = m.read(tree.body) if sym else m.block(tree.body)
    if m.output and (
        value is None
        or not isinstance(tree.body[-1], ast.Expr)
        or (
            isinstance(tree.body[-1].value, ast.Call)
            and isinstance(tree.body[-1].value.func, ast.Name)
            and tree.body[-1].value.func.id == "print"
        )
    ):
        value = "\n".join(m.output)
    require(value is not None)
    text = str(value) if sym else m.display(value)
    require(len(text) <= 1200)
    print(json.dumps({"ok": True, "value": text}))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # noqa: BLE001 - return only the failure class across the worker boundary
        print(json.dumps({"ok": False, "error": type(e).__name__}))
