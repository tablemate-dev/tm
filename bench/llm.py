"""A minimal Ollama chat client (no dependencies), copied from experiment-2."""
import json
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
    """think: None for the model's usual setting (see traits), or True/False to force it."""

    def __init__(self, model, seed=None, think=None, host=HOST, timeout=900):
        self.model, self.seed, self.think, self.host, self.timeout = model, seed, think, host, timeout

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
        req = urllib.request.Request(f"{self.host}/api/chat", data=json.dumps(body).encode(),
                                     headers={"Content-Type": "application/json"})
        start = time.time()
        with urllib.request.urlopen(req, timeout=self.timeout) as resp:
            data = json.load(resp)
        return {"content": data["message"].get("content", ""), "prompt_tokens": data.get("prompt_eval_count", 0),
                "output_tokens": data.get("eval_count", 0), "seconds": round(time.time() - start, 2),
                "load_seconds": data.get("load_duration", 0) / 1e9,
                "prefill_seconds": data.get("prompt_eval_duration", 0) / 1e9,
                "generate_seconds": data.get("eval_duration", 0) / 1e9}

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
