"""Reads openapi/openapi.json into a small intermediate form for the code generator.

This file is identical in every Click Ambassador SDK repository that generates its
typed surface with an in-repo generator; the language emitter lives in generate.py.
Python standard library only.
"""

import hashlib
import json
import re
from collections import OrderedDict

JSON = ("json",)


def pascal(s):
    return "".join(p[:1].upper() + p[1:] for p in re.split(r"[._\-\s]+", s) if p)


def camel(s):
    p = pascal(s)
    return p[:1].lower() + p[1:]


def snake(s):
    return re.sub(r"(?<=[a-z0-9])([A-Z])", r"_\1", s).replace("-", "_").lower()


def opt(t):
    return t if t[0] in ("opt", "json") else ("opt", t)


def unopt(t):
    return t[1] if t[0] == "opt" else t


class Field:
    def __init__(self, wire, type_, optional, doc):
        self.wire, self.type, self.optional, self.doc = wire, type_, optional, doc


class Model:
    def __init__(self, name, doc, origin):
        self.name, self.doc, self.origin, self.fields = name, doc, origin, []


class Param:
    def __init__(self, name, type_, required, doc):
        self.name, self.type, self.required, self.doc = name, type_, required, doc


class Op:
    pass


class Namespace:
    def __init__(self, path):
        self.path, self.ops, self.children = path, [], OrderedDict()


def _doc(s):
    """Description of a schema plus its allowed values, looking through a nullable wrapper."""
    parts = []
    variants = [s] + [v for k in ("anyOf", "oneOf") for v in s.get(k, []) if isinstance(v, dict)]
    for v in variants:
        if v.get("description") and v["description"] not in parts:
            parts.append(v["description"])
    for v in variants:
        if "enum" in v:
            parts.append("One of: " + ", ".join("`%s`" % e for e in v["enum"]) + ".")
            break
        if "const" in v:
            parts.append("Always `%s`." % v["const"])
            break
    return " ".join(parts)


class Spec:
    def __init__(self, path):
        raw = open(path, "rb").read()
        self.doc = json.loads(raw)
        self.sha256 = hashlib.sha256(raw).hexdigest()
        self.api_version = self.doc["info"]["version"]
        self.schemas = self.doc["components"]["schemas"]
        self.models = OrderedDict()
        self._origin = "component"
        self._aliases = {}  # a component that is not a plain object (a nullable one, a list), resolved once
        for name in self.schemas:
            if name != "Error":  # every SDK has its own hand-written error type
                self._ref_type(name)
        self.ops = []
        for path_, item in self.doc["paths"].items():
            for method, o in item.items():
                if isinstance(o, dict) and "operationId" in o:
                    self.ops.append(self._op(method.upper(), path_, o))
        self.root = Namespace([])
        for op in self.ops:
            node = self.root
            for seg in op.namespace:
                node = node.children.setdefault(seg, Namespace(node.path + [seg]))
            node.ops.append(op)

    # ---- schemas -> types -------------------------------------------------

    def _ref_type(self, name):
        s = self.schemas[name]
        if s.get("type") == "object" and "properties" in s:
            if name not in self.models:
                self._add_model(name, s)
            return ("ref", name)
        if name not in self._aliases:
            self._aliases[name] = self.typ(s, name)
        return self._aliases[name]

    def _add_model(self, name, s):
        if name in self.models:
            raise SystemExit("generated type name used twice: " + name)
        m = Model(name, s.get("description", ""), self._origin)
        self.models[name] = m
        required = set(s.get("required", []))
        for wire, ps in s["properties"].items():
            t = self.typ(ps, name + pascal(wire))
            m.fields.append(Field(wire, unopt(t), wire not in required or t[0] == "opt", _doc(ps)))
        return m

    def typ(self, s, hint):
        if not s:
            return JSON
        if "$ref" in s:
            return self._ref_type(s["$ref"].rsplit("/", 1)[1])
        for k in ("anyOf", "oneOf"):
            if k in s:
                non = [v for v in s[k] if v.get("type") != "null"]
                t = self.typ(non[0], hint) if len(non) == 1 else JSON
                return opt(t) if len(non) < len(s[k]) else t
        t = s.get("type")
        if isinstance(t, list):
            non = [x for x in t if x != "null"]
            base = self.typ(dict(s, type=non[0]), hint) if len(non) == 1 else JSON
            return opt(base) if "null" in t else base
        if t == "string":
            return ("date",) if s.get("format") == "date-time" else ("str",)
        if t == "integer":
            return ("int",)
        if t == "number":
            return ("num",)
        if t == "boolean":
            return ("bool",)
        if t == "array":
            return ("list", self.typ(s.get("items", {}), hint + "Item"))
        if t == "object":
            if s.get("properties"):
                self._add_model(hint, s)
                return ("ref", hint)
            ap = s.get("additionalProperties")
            if isinstance(ap, dict) and ap:
                return ("map", self.typ(ap, hint + "Value"))
            return ("map", JSON)
        if all(isinstance(v, str) for v in s.get("enum", [s.get("const", 0)])):
            return ("str",)
        return JSON

    # ---- operations -------------------------------------------------------

    def _op(self, method, path, o):
        op = Op()
        op.id, op.method, op.path = o["operationId"], method, path
        op.pascal = pascal(op.id)
        segs = op.id.split(".")
        op.namespace, op.name = segs[:-1], segs[-1]
        op.summary, op.description = o.get("summary", ""), o.get("description", "")
        op.audience = o.get("x-ca-audience", "any")
        op.scopes = o.get("x-ca-scopes", [])
        op.flags = o.get("x-ca-flags", {})
        op.mutates = bool(op.flags.get("mutates", method != "GET"))
        op.dry_run = bool(o.get("x-ca-dry-run"))
        op.public = o.get("security") == []
        op.path_params = re.findall(r"\{(\w+)\}", path)
        op.query = []
        for p in o.get("parameters", []):
            if p.get("in") == "query":
                op.query.append(Param(p["name"], unopt(self.typ(p["schema"], "")), bool(p.get("required")), _doc(dict(p["schema"], description=p.get("description") or p["schema"].get("description", "")))))
        self._origin = "params"
        op.body, op.body_required, op.body_schema = None, False, None
        rb = o.get("requestBody")
        if rb:
            op.body_schema = rb["content"]["application/json"]["schema"]
            op.body = self.typ(op.body_schema, op.pascal + "Params")
            op.body_required = bool(rb.get("required"))
        self._origin = "response"
        code = sorted(c for c in o["responses"] if c.startswith("2"))[0]
        op.status = int(code)
        content = o["responses"][code].get("content", {})
        op.csv = "text/csv" in content
        schema = content["application/json"]["schema"]
        op.response_schema = schema
        props = schema["properties"]
        data = props["data"]
        is_list = data.get("type") == "array"
        if list(props) == ["data"]:
            op.kind = "data"
            op.returns = ("list", self.typ(data["items"], op.pascal + "Item")) if is_list else self.typ(data, op.pascal + "Data")
        elif sorted(props) == ["data", "pagination"] and is_list:
            op.kind = "page"
            op.returns = ("list", self.typ(data["items"], op.pascal + "Item"))
        else:
            op.kind = "envelope"
            op.returns = ("ref", self._add_model(op.pascal + "Response", schema).name)
        self._origin = "component"
        names = [q.name for q in op.query]
        op.paginate = None
        if is_list and "pagination" in props:
            op.paginate = "offset" if "limit" in names and "offset" in names else "page" if "page" in names else None
        op.item = op.returns[1] if op.paginate and op.kind == "page" else None
        if op.paginate and op.kind == "envelope":
            op.item = next(f.type[1] for f in self.models[op.returns[1]].fields if f.wire == "data")
        return op

    def namespaces(self):
        """Every namespace node, parents first."""
        out, todo = [], list(self.root.children.values())
        while todo:
            n = todo.pop(0)
            out.append(n)
            todo = list(n.children.values()) + todo
        return out

    # ---- example values, for the offline tests ----------------------------

    def sample(self, s, depth=0):
        if not s:
            return "any"
        if "$ref" in s:
            return self.sample(self.schemas[s["$ref"].rsplit("/", 1)[1]], depth)
        for k in ("anyOf", "oneOf"):
            if k in s:
                non = [v for v in s[k] if v.get("type") != "null"]
                return self.sample(non[0], depth) if non else None
        if "const" in s:
            return s["const"]
        if "enum" in s:
            return s["enum"][0]
        t = s.get("type")
        if isinstance(t, list):
            t = [x for x in t if x != "null"][0]
        if t == "string":
            return {"date-time": "2026-01-02T03:04:05.678Z", "date": "2026-01-02", "uuid": "3f2b8c1e-4d5a-4e6f-8a9b-0c1d2e3f4a5b", "uri": "https://example.com/x"}.get(s.get("format"), "text")
        if t == "integer":
            return max(1, s.get("minimum", 1))
        if t == "number":
            return 1.5
        if t == "boolean":
            return True
        if t == "array":
            return [self.sample(s.get("items", {}), depth + 1)]
        if t == "object":
            out = {k: self.sample(v, depth + 1) for k, v in s.get("properties", {}).items()}
            ap = s.get("additionalProperties")
            if not out and ap is not False:
                out["key"] = self.sample(ap if isinstance(ap, dict) else {}, depth + 1)
            return out
        return "any"

    def fixtures(self):
        """operation id -> a request that satisfies the schema and the response the mock answers."""
        out = OrderedDict()
        for op in self.ops:
            params = self.doc["paths"][op.path][op.method.lower()].get("parameters", [])
            query = {p["name"]: self.sample(p["schema"]) for p in params if p.get("in") == "query"}
            out[op.id] = OrderedDict(
                method=op.method,
                path=op.path,
                pathParams={n: "id-" + n for n in op.path_params},
                query=query,
                body=self.sample(op.body_schema) if op.body_schema else None,
                status=op.status,
                response=self.sample(op.response_schema),
            )
        return out


def doc_lines(text, width=100):
    """Wraps prose to lines of at most `width` characters."""
    out = []
    for para in (text or "").split("\n"):
        line = ""
        for word in para.split():
            if line and len(line) + 1 + len(word) > width:
                out.append(line)
                line = word
            else:
                line = (line + " " + word).strip()
        out.append(line)
    while out and not out[-1]:
        out.pop()
    return out
