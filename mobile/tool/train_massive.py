"""Train the offline Spanish intent classifier using only the MASSIVE 1.1 train split."""
import argparse
import hashlib
import json
import random
import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SHA256 = "310462a79fa181ff83c643a8d356c7b8155fd37a25e80a77ba3ca9b29305c4a5"


def features(text):
    text = text.lower().translate(str.maketrans("áéíóúü", "aeiouu"))
    words = re.findall("[a-zñ]+|[0-9]+", text)
    words = ["#" if word.isdigit() else word for word in words]
    return tuple(dict.fromkeys(words + [a + "_" + b for a, b in zip(["^"] + words, words + ["$"])]))


def scores(tokens, weights, count):
    result = [0] * count
    for token in tokens:
        for label, value in weights.get(token, {}).items():
            result[label] += value
    return result


def train(examples, count):
    # Average each weight over training steps, then quantize to tenths.
    freq = Counter(word for tokens, _ in examples for word in tokens)
    weights = defaultdict(Counter)
    totals = defaultdict(Counter)
    rng = random.Random(42)
    steps = 8 * len(examples)
    remaining = steps
    for _ in range(8):
        rng.shuffle(examples)
        for tokens, target in examples:
            values = scores(tokens, weights, count)
            guess = max(range(count), key=values.__getitem__)
            if guess != target:
                for token in tokens:
                    if freq[token] < 2:
                        continue
                    weights[token][target] += 1
                    weights[token][guess] -= 1
                    totals[token][target] += remaining
                    totals[token][guess] -= remaining
            remaining -= 1
    return {word: {i: round(v * 10 / steps) for i, v in row.items() if round(v * 10 / steps)}
            for word, row in sorted(totals.items())}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path, help="1.1/data/es-ES.jsonl")
    args = parser.parse_args()
    raw = args.source.read_bytes()
    if hashlib.sha256(raw).hexdigest() != SHA256:
        raise ValueError("Expected original MASSIVE 1.1 es-ES.jsonl")
    rows = [json.loads(line) for line in raw.splitlines()]
    labels = sorted({row["intent"] for row in rows if row["partition"] == "train"})
    def split(name):
        return [(features(row["utt"]), labels.index(row["intent"])) for row in rows if row["partition"] == name]
    examples = split("train")
    weights = train(examples, len(labels))
    # Sparse pairs of class index and weight. No sentences or worker metadata.
    packed = {word: [v for pair in sorted(row.items()) for v in pair] for word, row in weights.items() if row}
    output = ROOT / "assets/massive/es.json"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps({"labels": labels, "weights": packed}, ensure_ascii=False,
                                 separators=(",", ":")) + "\n", encoding="utf8", newline="\n")
    print(len(labels), "intents,", len(examples), "training rows,", output.stat().st_size, "bytes")
    for name in ["dev", "test"]:
        sample = split(name)
        correct = accepted = accepted_correct = 0
        for tokens, target in sample:
            values = scores(tokens, weights, len(labels))
            best, second = sorted(range(len(labels)), key=values.__getitem__, reverse=True)[:2]
            correct += best == target
            if values[best] - values[second] >= 25:
                accepted += 1
                accepted_correct += best == target
        print(name, correct, "/", len(sample), f"{correct / len(sample):.2%}")
        print("margin >= 25:", accepted_correct, "/", accepted, f"{accepted_correct / accepted:.2%}")


if __name__ == "__main__":
    main()
