"""Routing is advisory. Partial transcripts can only warm a local template cache."""
import json
import re
import time
import numpy as np
from detectors import runtime, timed
from fetch import ASSETS, ROOT

EXAMPLES = {
    "control": ["stop talking", "pause the reply", "repeat the last sentence", "speak slower"],
    "search": ["look up the latest news", "search the web", "find today's price", "check the weather online"],
    "reason": ["solve the equation", "write and debug code", "compare these options in depth", "prove a theorem"],
    "chat": ["tell me a story", "hello how are you", "rewrite my message", "what does this word mean"]
}

# Split before any threshold is selected. Corrections intentionally change the route.
CASES = {
    "control": [
        "Stop reading now", "Please say that again", "Could you slow down a bit", "Pause for a moment",
        "Go back one sentence", "Skip this answer", "Can you speed up your voice", "I want you to stop",
        "Sorry could you repeat yourself", "No wait let me finish", "Quiet please", "Search online actually stop speaking"],
    "search": [
        "What is the weather in Paris right now", "Find the latest news on solar panels", "Look up the current exchange rate",
        "What movies opened this week", "Search the internet for dog friendly hotels", "Check the train schedule for tomorrow",
        "Find a source for this claim online", "Who won the game last night", "What is the price of copper today",
        "Browse the web for new laptops", "When does the museum close today", "Explain the eclipse actually find the next date online"],
    "reason": [
        "Prove the square root of two is irrational", "Debug my Python code", "Compare both mortgage options and show your math",
        "Solve this system of linear equations", "Write a Swift parser with tests", "Design an algorithm for finding duplicates",
        "Calculate the compound interest over five years", "Explain the tradeoffs of these designs in depth",
        "Why does this recursion never terminate", "Review this database migration for errors",
        "Evaluate the argument and give counterexamples", "Do not search instead write a sorting function"],
    "chat": [
        "Good morning how is it going", "Give me a short poem about cats", "What does patient mean",
        "Rewrite my note to sound friendlier", "Tell me a silly joke", "Translate good morning into German",
        "Name a color that matches blue", "What is a telescope", "Tell me a bedtime story",
        "Write a birthday greeting", "Summarize this paragraph briefly", "Forget the weather just say hello"]
}


class Lexical:
    name = "Word overlap"

    def predict(self, text):
        words = set(re.findall("[a-z]+", text.lower()))
        scores = [max(len(words.intersection(x.split())) for x in lines) for lines in EXAMPLES.values()]
        return list(EXAMPLES)[int(np.argmax(scores))] if max(scores) else "chat"


class MiniLM:
    name = "MiniLM INT8"

    def __init__(self):
        from tokenizers import Tokenizer
        self.t = Tokenizer.from_file(str(ASSETS / "all-MiniLM-L6-v2/tokenizer.json"))
        self.net = runtime("all-MiniLM-L6-v2/model_qint8_arm64.onnx")
        self.refs = [(name, self.embed(text)) for name, lines in EXAMPLES.items() for text in lines]

    def embed(self, text):
        ids = np.array([self.t.encode(text).ids], np.int64)
        x = self.net.run(None, dict(input_ids=ids, token_type_ids=np.zeros_like(ids),
                                   attention_mask=np.ones_like(ids)))[0][0].mean(axis=0)
        return x / max(np.linalg.norm(x), 1e-8)

    def predict(self, text):
        vec = self.embed(text)
        return max(self.refs, key=lambda row: vec @ row[1])[0]


class SmallLM:
    name = "SmolLM2 135M"

    def __init__(self):
        from transformers import AutoModelForCausalLM, AutoTokenizer
        path = ASSETS / "smol"
        self.t = AutoTokenizer.from_pretrained(path, local_files_only=True)
        self.model = AutoModelForCausalLM.from_pretrained(path, local_files_only=True,
                                                         use_safetensors=True).eval()
        self.choices = "ABCD"
        self.ids = [self.t.encode(k, add_special_tokens=False)[0] for k in self.choices]
        self.instruction = "Classify the request. Answer with one letter only.\n" + "\n".join(
            f"{key} {name}: {', '.join(lines)}" for key, (name, lines) in zip(self.choices, EXAMPLES.items(), strict=True))

    def predict(self, text):
        import torch
        prompt = self.t.apply_chat_template(
            [{"role": "system", "content": self.instruction}, {"role": "user", "content": text}],
            add_generation_prompt=True, return_tensors="pt")
        with torch.inference_mode():
            scores = self.model(input_ids=prompt, logits_to_keep=1).logits[0, -1, self.ids]
        return list(EXAMPLES)[int(scores.argmax())]


def measure(router):
    from tokenizers import Tokenizer
    encoder = Tokenizer.from_file(str(ASSETS / "smol/tokenizer.json"))
    router.predict("warm up")
    for target, lines in CASES.items():
        for index, text in enumerate(lines):
            words = text.split()
            final, final_ms = timed(text, router.predict)
            for part in (40, 70):
                prefix = " ".join(words[:max(1, len(words)*part//100)])
                guess, cost = timed(prefix, router.predict)
                # This only constructs local token IDs. Never dispatch a tool or issue a request.
                template = json.dumps({"intent": guess, "examples": EXAMPLES[guess]})
                _, prep = timed(template, encoder.encode)
                yield dict(id=f"{target}-{index}", holdout=index % 3 == 2, target=target, router=router.name,
                           prefix=part, guess=guess, final=final, decision=round(final_ms, 4),
                           early=round(cost, 4), prepare=round(prep, 5))


if __name__ == "__main__":
    import torch
    torch.set_num_threads(1)
    rows = []
    for model in [Lexical, MiniLM, SmallLM]:
        samples = list(measure(model()))
        print(model.name, sum(x["final"] == x["target"] for x in samples[::2]), flush=True)
        rows.extend(samples)
    (ROOT / "routing.json").write_text(json.dumps(rows))
