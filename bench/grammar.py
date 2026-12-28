"""tablemate's grammar for constrained decoding, in GBNF (llama.cpp's): the LLM can only write what reads.

    python -m bench.grammar              the grammar
    python -m bench.grammar FILE.tm...   which of these models it accepts, and where it stops reading the others

It is the first stage: the syntax, with any names. Which tables, columns and rows exist is for the translator.
It follows src/ir.pl's grammar, but for what helps an LLM:
- tuples are as long as their columns, and names are never keywords;
- SOLVE is left out: it is for people who compare goals and requirements, and the LLM's guide doesn't have it;
- decimals and / are let through, as is a FOREACH with nothing to repeat or a condition with no comparison: the
  translator explains what to write instead, and an LLM that can't write 0.5 when it means it writes something worse
  (0*0*0 + 0*0*0 + ..., to the end of its context);
- a reply may have text around its ``` code blocks, and a block may stop early: an LLM that has second thoughts and
  can't leave the block writes them in comments, without end. So lines of comment in a row are few too;
- no text can be read in very many ways at once (each kind of phrase starts in one rule only), or the server slows down
  to a stop: nested lookups and aggregates would double the readings at each level.
"""
import re
import sys
from functools import lru_cache
from pathlib import Path

KEYWORDS = """GLOBAL TABLE KNOWN UNKNOWN CONSTRAINT OBJECTIVE ANSWER IN NOT AND OR WHENEVER FOREACH LOCAL MUSTBE MINIMIZE
MAXIMIZE SUM COUNT MAX MIN ABS FOR DOMAIN ALLDIFFERENT OF ROWS FILE IF THEN ELSE HOLDS SOLVE WITHOUT""".split()
CONNECTIVES = "IN FOR AND OR NOT WHENEVER OF IF THEN ELSE".split()      # not names in any case (ir.pl, mistyped_keyword/3)
MAX_COLUMNS = 12                                                        # of a list of tuples


def name_rules():
    """name: a word that is no keyword, as a tree of the keywords' letters."""
    words = set(KEYWORDS) | {f(k) for k in CONNECTIVES for f in (str.lower, str.capitalize)}
    prefixes = sorted({w[:i] for w in words for i in range(len(w) + 1)})
    rules = []
    for p in prefixes:
        nexts = sorted({w[len(p)] for w in words if w.startswith(p) and len(w) > len(p)})
        first = "a-zA-Z_" if not p else "a-zA-Z0-9_"
        others = "".join(c for c in map(chr, range(128)) if re.match(f"[{first}]", c) and c not in nexts)
        alternatives = [f'"{c}" {rule(p + c)}' for c in nexts] + [f"[{others}] [a-zA-Z0-9_]{{0,40}}"]
        if p and p not in words:
            alternatives.append('""')
        rules.append(f"{rule(p)} ::= " + " | ".join(alternatives))
    return rules


def rule(prefix):
    return "name" if not prefix else "n-" + "".join(c if c.islower() else c.lower() + "-" for c in prefix).strip("-") + \
        ("-u" if prefix.isupper() else "-c" if prefix[0].isupper() else "")


def tuple_rules():
    """KNOWN (A, B) IN ((a, 1), (b, 2)): for each number of columns, tuples of as many values."""
    rules = [f'tuples ::= {" | ".join(f"tuples{n}" for n in range(2, MAX_COLUMNS + 1))}']
    comma = ' w "," w '
    for n in range(2, MAX_COLUMNS + 1):
        rules.append(f'tuples{n} ::= "(" w {comma.join(["name"] * n)} w ")" ss "IN" wd "(" wc tuple{n} (wc "," wc tuple{n})* wc ")"')
        rules.append(f'tuple{n} ::= "(" w {comma.join(["cell"] * n)} w ")"')
    return rules


RULES = r'''
root ::= text? block (text? block){0,3}
text ::= [^`]{1,1500} "\n"
block ::= "```" [a-z]{0,12} "\n" skip model "```" s "\n"{0,3}
model ::= (global | answer)* table (global | table | answer | constraint)* objective? answer?

# --- blanks: s and ss within a line, w where a line may break, wc and wd (after IN) also with a comment; eol and skip end a line. At most 13 lines of comment in a row
s ::= [ ]{0,60}
ss ::= [ ]{1,60}
w ::= s ("\n" s){0,2}
ww ::= ss | s ("\n" s){1,2}
wc ::= s (comment? "\n" s){0,3}
wd ::= ss | s (comment? "\n" s){1,3}
comment ::= "#" [^\n]{0,300}
eol ::= s comment? "\n" skip
skip ::= (s "\n"){0,3} (s comment "\n" (s "\n"){0,2}){0,12}

# --- blocks
global ::= s "GLOBAL" ss name s "=" wc (list | domain | expr | data | file) eol
table ::= s "TABLE" ss name eol column+
column ::= s ("KNOWN" ss known | "UNKNOWN" ss name ss "IN" wd values) eol
known ::= name ss "IN" wd (values | rows | file) | tuples | names ss "IN" wd (rows | file | name) | matrix | vector
values ::= range | list | domain | name
names ::= "(" w name (w "," w name)+ w ")"
rows ::= source-rows (w "," w source-rows)*
source-rows ::= "ROWS" s "(" w argument (w "," w argument)* w ")" ww "OF" ss name tests?
file ::= "FILE" s "(" s "\"" [^"\\\n]{1,100} "\"" s ")"
matrix ::= "(" w name ss "IN" ss values w "," w name ss "IN" ss values w "," w name w ")" ss "IN" wd (file | name | data-rows)
vector ::= "(" w name ss "IN" ss values w "," w name w ")" ss "IN" wd (file | name | list)
data-rows ::= "(" wc row (wc "," wc row)* wc ")"
data ::= "(" wc data-row (wc "," wc data-row)* wc ")"
data-row ::= "(" w cell (w "," w cell)* w ")"
row ::= "(" w value (w "," w value)* w ")"
cell ::= value | "(" w (value (w "," w value)*)? w ")"
list ::= "(" w value (w "," w value)* w ")"
value ::= name | "-"? int
answer ::= s "ANSWER" ss name (s "," s name)* eol
constraint ::= s "CONSTRAINT" ss name eol ((local | mustbe)+ (foreach (local | mustbe)+)? | foreach (local | mustbe)+)
objective ::= s "OBJECTIVE" ss name eol (foreach | local)* (s ("MINIMIZE" | "MAXIMIZE") ss expr eol)?

# --- statements
foreach ::= s "FOREACH" ss loops (eol | ss)
loops ::= loop (s "," w loop)*
loop ::= name ss "IN" ss source
local ::= s "LOCAL" ss name s "=" w argument (eol | ss)
mustbe ::= s "MUSTBE" ss cond (ww "WHENEVER" ss cond)? eol
source ::= domain | list | expr (".." expr)?

# --- conditions and expressions, in one: a condition in parentheses is also a number
cond ::= and-or (ww ("AND" | "OR") ww and-or)*
and-or ::= ("NOT" s){0,3} ("ALLDIFFERENT" s "(" w reference w ")" | expr relation?)
relation ::= w ("=" | "<>" | "!=" | "<=" | ">=" | "<" | ">") w expr | ww ("NOT" ss)? "IN" s source
expr ::= "-"? term (w [+-] w term){0,60}
term ::= factor (s ("*" w "-"? factor | "//" w factor | "/" s int | "%" w factor)){0,6}
factor ::= primary (s "^" w primary)?
primary ::= int ("." [0-9]{1,6})? | aggregate | reference | "(" w (choice | cond) w ")"
reference ::= name tests? ("." name)?
choice ::= "IF" s cond ww "THEN" ss expr ww "ELSE" ss argument
argument ::= choice | expr
range ::= expr ".." expr
int ::= [0-9]{1,12}

# --- lookups and aggregates
tests ::= "[" w test (w "," w test)* w "]"
test ::= ("NOT" s){0,3} expr (relation (ww ("AND" | "OR") ww and-or)* | (ww ("AND" | "OR") ww and-or)+)
domain ::= "DOMAIN" s "(" s name tests? "." name s ")"
aggregate ::= "COUNT" s "(" w cond for? w ")" | ("SUM" | "ABS") s "(" w argument for? w ")" | ("MAX" | "MIN") s "(" w argument (for | (w "," w argument)+)? w ")"
for ::= ww "FOR" ss loop (s "," w loop)?
'''


def grammar():
    lines = [line for line in RULES.strip().splitlines() if line and not line.startswith("#")]
    return "\n".join(lines + tuple_rules() + name_rules()) + "\n"


# --- a reader of GBNF, to check the grammar without an LLM -----------------------------------------------------

class Reader:
    """What a grammar accepts: ends(rule, i) is the set of the places where rule, started at i, may end."""

    def __init__(self, text):
        self.rules = {}
        for line in text.splitlines():
            name, _, body = line.partition(" ::= ")
            self.toks = re.findall(r'"(?:[^"\\]|\\.)*"|\[\^?(?:[^\]\\]|\\.)*\]|\{\d+(?:,\d*)?\}|[\w-]+|[()|*+?]', body)
            self.at = 0
            self.rules[name] = self.alternatives()
            assert self.at == len(self.toks), (name, self.toks[self.at:])
        for used in {n for body in self.rules.values() for n in self.used(body)}:
            assert used in self.rules, f"no rule {used}"

    def used(self, node):
        if node[0] == "rule":
            yield node[1]
        for part in node[1:]:
            for n in part if isinstance(part, list) else [part]:
                if isinstance(n, tuple):
                    yield from self.used(n)

    def alternatives(self):
        options = [self.sequence()]
        while self.at < len(self.toks) and self.toks[self.at] == "|":
            self.at += 1
            options.append(self.sequence())
        return options[0] if len(options) == 1 else ("or", options)

    def sequence(self):
        items = []
        while self.at < len(self.toks) and self.toks[self.at] not in "|)":
            t = self.toks[self.at]
            self.at += 1
            if t == "(":
                node = self.alternatives()
                self.at += 1
            elif t[0] == '"':
                node = ("text", t[1:-1].replace("\\n", "\n").replace('\\"', '"').replace("\\\\", "\\"))
            elif t[0] == "[":
                node = ("chars", re.compile(t))
            else:
                node = ("rule", t)
            if self.at < len(self.toks) and (m := re.fullmatch(r"([*+?])|\{(\d+)(?:(,)(\d*))?\}", self.toks[self.at])):
                self.at += 1
                low, high = {"*": (0, None), "+": (1, None), "?": (0, 1)}.get(m[1]) or (
                    int(m[2]), int(m[4]) if m[4] else None if m[3] else int(m[2]))
                node = ("many", node, low, high)
            items.append(node)
        return items[0] if len(items) == 1 else ("all", items)

    def accepts(self, text):
        """None if the grammar accepts text, or else the farthest place that it reads."""
        self.text, self.far, self.memo = text, 0, {}
        sys.setrecursionlimit(100000)
        return None if len(text) in self.ends(("rule", "root"), 0) else self.far

    def ends(self, node, i):
        kind = node[0]
        if kind == "text":
            t = node[1]
            if self.text.startswith(t, i):
                self.far = max(self.far, i + len(t))
                return {i + len(t)}
            return set()
        if kind == "chars":
            if i < len(self.text) and node[1].match(self.text[i]):
                self.far = max(self.far, i + 1)
                return {i + 1}
            return set()
        if kind == "rule":
            key = node[1], i
            if key not in self.memo:
                self.memo[key] = self.ends(self.rules[node[1]], i)
            return self.memo[key]
        if kind == "or":
            return set().union(*(self.ends(n, i) for n in node[1]))
        if kind == "all":
            here = {i}
            for n in node[1]:
                here = set().union(*(self.ends(n, j) for j in here)) if here else here
            return here
        _, inner, low, high = node
        seen, here, count = ({i} if low == 0 else set()), {i}, 0
        while here and (high is None or count < high):
            here = set().union(*(self.ends(inner, j) for j in here))
            count += 1
            if count >= low:
                here -= seen
                seen |= here
        return seen


def reply(model):
    """A model as the reply that the grammar describes: without the request in its first comments, and the ends of the long ones."""
    model = re.sub(r"\A(\s*#.*\n)+", "", model)
    model = re.sub(r"(?m)^(\s*#.{0,300}).*$", r"\1", model)
    return "```\n" + model.strip("\n") + "\n```"


def main(files):
    if not files:
        print(grammar(), end="")
        return 0
    reader, bad = Reader(grammar()), 0
    for f in files:
        text = reply(Path(f).read_text())
        at = reader.accepts(text)
        bad += at is not None
        print(f"{f}: " + ("ok" if at is None else f"line {text.count(chr(10), 0, at)}: stops after {text[max(0, at - 60):at]!r}, at {text[at:at + 20]!r}"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
