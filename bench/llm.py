"""A minimal Ollama chat client (no dependencies), copied from experiment-2."""
import json
import re
import subprocess
import time
import urllib.error
import urllib.request

HOST = "http://127.0.0.1:11434"
NUM_CTX = 16384


def traits(model):
    """Settings some models need (sending think to a model without it is an error); see Playground+."""
    if model.startswith("gpt-oss"):
        return {"think": "low"}
    if model.startswith("qwen3"):
        return {"think": False}
    return {}


class Ollama:
    """think: None for the model's usual setting (see traits), or True/False to force it.
    grammar: a GBNF grammar that every reply must follow (see constrained)."""

    def __init__(self, model, seed=None, think=None, host=HOST, timeout=900, grammar=None):
        self.model, self.seed, self.think, self.host, self.timeout = model, seed, think, host, timeout
        self.grammar = grammar

    def post(self, url, body):
        req = urllib.request.Request(url, data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            return json.load(resp)

    def chat(self, messages, format=None):
        """The reply's text, with usage: {"content", "prompt_tokens", "output_tokens", "seconds", and the
        server's "load_seconds", "prefill_seconds", "generate_seconds"}. format: a JSON schema the reply must
        follow (constrained decoding)."""
        options = {"num_ctx": NUM_CTX}
        if self.seed is not None:
            options["seed"] = self.seed
        body = {"model": self.model, "messages": messages, "stream": False, "options": options, **traits(self.model)}
        if self.think is not None:
            body["think"] = self.think
        if format is not None:
            body["format"] = format
        start = time.time()
        if self.grammar is not None:
            return self.constrained(body, start)
        data = self.post(f"{self.host}/api/chat", body)
        return {"content": data["message"].get("content", ""), "prompt_tokens": data.get("prompt_eval_count", 0),
                "output_tokens": data.get("eval_count", 0), "seconds": round(time.time() - start, 2),
                "load_seconds": data.get("load_duration", 0) / 1e9,
                "prefill_seconds": data.get("prompt_eval_duration", 0) / 1e9,
                "generate_seconds": data.get("eval_duration", 0) / 1e9}

    def constrained(self, body, start):
        """chat with the grammar. Ollama has no option for one, but the llama-server that it runs does: Ollama
        writes the prompt, and keeps the model loaded, and the server is asked directly, with Ollama's sampling
        (without a grammar, the replies are then the same as Ollama's)."""
        prompt = self.post(f"{self.host}/api/chat", {**body, "_debug_render_only": True, "keep_alive": "30m"}
                           )["_debug_info"]["rendered_template"].removeprefix("<bos>")          # the server adds its own
        show = self.post(f"{self.host}/api/show", {"model": self.model})
        sampling = {k: float(v) for k, v in re.findall(r"^(temperature|top_p|top_k|min_p|repeat_penalty)\s+(\S+)$",
                                                       show.get("parameters", ""), re.M)}
        if "top_k" in sampling:
            sampling["top_k"] = int(sampling["top_k"])
        data = self.post(f"http://127.0.0.1:{self.server_port(show)}/completion",
                         {"prompt": prompt, "grammar": self.grammar, "min_p": 0.0, "repeat_penalty": 1.0, **sampling,
                          **({} if self.seed is None else {"seed": self.seed})})
        timings = data["timings"]
        return {"content": data["content"], "prompt_tokens": data["tokens_evaluated"], "output_tokens": data["tokens_predicted"],
                "seconds": round(time.time() - start, 2), "load_seconds": 0.0,
                "prefill_seconds": timings["prompt_ms"] / 1e3, "generate_seconds": timings["predicted_ms"] / 1e3}

    def server_port(self, show):
        """The port of the llama-server that Ollama runs for this model, found by the model's file."""
        blob = re.search(r"^FROM \S*(sha256-\w+)", show["modelfile"], re.M)[1]
        running = subprocess.run(["ps", "axww", "-o", "args"], capture_output=True, text=True, check=True).stdout
        for line in running.splitlines():
            if "llama-server" in line and blob in line and (port := re.search(r"--port (\d+)", line)):
                return port[1]
        raise RuntimeError(f"no llama-server of Ollama's runs {self.model}: a grammar needs an Ollama that uses one")

    def warm_up(self):
        """Load the model, so that loading is not counted in the first attempt."""
        self.chat([{"role": "user", "content": "Hi"}])


def installed(host=HOST):
    try:
        with urllib.request.urlopen(f"{host}/api/tags", timeout=5) as resp:
            return {m["name"] for m in json.load(resp)["models"]}
    except (urllib.error.URLError, OSError):
        return None


class Scripted:
    """Replies from a list, or from a function of the messages: a stand-in for tests and dry runs."""

    def __init__(self, replies, model="scripted"):
        self.replies, self.model, self.seed = replies, model, None

    def chat(self, messages, format=None):
        content = self.replies(messages) if callable(self.replies) else self.replies.pop(0)
        return {"content": content, "prompt_tokens": 0, "output_tokens": 0, "seconds": 0.0,
                "load_seconds": 0.0, "prefill_seconds": 0.0, "generate_seconds": 0.0}

    def warm_up(self):
        pass
