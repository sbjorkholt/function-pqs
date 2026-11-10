"""
Annotate parliamentary questions with function labels using the Claude API.

Reads the questions file (data/annotation/questions.jsonl), sends each selected
question to the model `--draws` times, and
writes one JSONL record per draw with the returned main/sub categories and the
token usage for that call. Pooling draws into soft labels is done downstream by
src/r/build_llm_soft_labels.R.

The prompt lives in data/annotation/<version>/prompt.md (label_version.py). Its
category blocks are
marked <!-- SHUFFLE --> and are emitted in a rotated order, because models
over-select whichever option is listed first. Rotations are drawn from a small
fixed set rather than reshuffled per call: a fresh shuffle every time would give
every request a different prefix and defeat prompt caching, which is most of the
cost at scale.

Usage:
    python src/python/annotate_with_claude.py \
        --qids data/crosscoding/prompt_test_split.csv --where split=tune \
        --prompt data/annotation/v2/rounds/2/prompt.md \
        --output data/annotation/v2/rounds/2/labels.jsonl --draws 3

The API key is read from ANTHROPIC_API_KEY, falling back to ~/.Renviron.
"""

import argparse
import csv
import json
import os
import random
import re
import sys
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

API_URL     = "https://api.anthropic.com/v1/messages"
from label_version import PROMPT_PATH, QUESTIONS_PATH

CATEGORIES = {
    "ansvarliggjøring":             "account",
    "informasjonsinnhenting":       "infogather",
    "personlig representasjon":     "persrep",
    "partipolitisk representasjon": "partyrep",
    "obstruksjon":                  "obstruct",
}


def read_api_key():
    key = os.environ.get("ANTHROPIC_API_KEY")
    if key:
        return key
    renviron = os.path.expanduser("~/.Renviron")
    if os.path.exists(renviron):
        for line in open(renviron, encoding="utf-8"):
            if line.startswith("ANTHROPIC_API_KEY"):
                return line.split("=", 1)[1].strip().strip('"').strip("'")
    sys.exit("No API key: set ANTHROPIC_API_KEY or add it to ~/.Renviron")


def add_question_arguments(parser):
    """Arguments that say which questions to annotate; shared with annotate_batch.py."""
    parser.add_argument("--input", default=QUESTIONS_PATH,
                        help="JSONL with 'qid' and 'text' fields")
    parser.add_argument("--sample", choices=["main", "human_coded"],
                        help="only questions of this sample (the in_<sample>_sample field)")
    parser.add_argument("--qids", help="CSV with a qid column; only these questions")
    parser.add_argument("--where", help="COLUMN=VALUE, keeps only the matching rows of --qids")


def load_questions(args):
    """Read the questions file and apply --sample, --qids and --where."""
    questions = [json.loads(line) for line in open(args.input, encoding="utf-8")]
    if args.sample:
        questions = [q for q in questions if q.get(f"in_{args.sample}_sample")]
    if args.where and not args.qids:
        sys.exit("--where needs --qids")
    if args.qids:
        rows = list(csv.DictReader(open(args.qids, encoding="utf-8", newline="")))
        if args.where:
            column, value = args.where.split("=", 1)
            rows = [row for row in rows if row[column] == value]
        wanted = {row["qid"] for row in rows}
        missing = wanted - {q["qid"] for q in questions}
        if missing:
            sys.exit(f"{len(missing)} ids in {args.qids} are not in {args.input}, e.g. {sorted(missing)[:3]}")
        questions = [q for q in questions if q["qid"] in wanted]
    if not questions:
        sys.exit("no questions selected")
    return questions


def load_prompt_parts(path=PROMPT_PATH):
    """Split the prompt into (preamble, category blocks, closing instructions)."""
    body = open(path, encoding="utf-8").read().split("## SYSTEM", 1)[1].split("## USER", 1)[0]
    preamble, rest = body.split("<!-- SHUFFLE -->", 1)
    blocks = rest.split("<!-- SHUFFLE -->")
    split_at = blocks[-1].find("### Assignment")
    if split_at < 0:
        sys.exit("Prompt format changed: no '### Assignment' section after the categories")
    blocks[-1], closing = blocks[-1][:split_at], blocks[-1][split_at:]
    blocks = [b.strip() for b in blocks]
    if len(blocks) != len(CATEGORIES):
        sys.exit(f"Expected {len(CATEGORIES)} category blocks, found {len(blocks)}")
    return preamble.strip(), blocks, closing.strip()


def build_rotations(n_blocks, n_rotations, seed=382132):
    """A small fixed set of category orders, so each order's prefix can be cached."""
    rng = random.Random(seed)
    orders = []
    while len(orders) < n_rotations:
        order = list(range(n_blocks))
        rng.shuffle(order)
        if order not in orders:
            orders.append(order)
    return orders


def parse_labels(text):
    """
    Extract the first JSON object in the response and normalise the labels.

    Takes the *first* object rather than the widest brace match: models
    occasionally emit a second object, and a greedy match would span both and
    fail to parse. Labels are matched case-insensitively because the returned
    casing is not reliable.
    """
    decoder = json.JSONDecoder()
    start = text.find("{")
    if start < 0:
        return None, None, "no JSON object in response"
    try:
        parsed, _ = decoder.raw_decode(text[start:])
    except json.JSONDecodeError as err:
        return None, None, f"unparseable JSON: {err}"

    def normalise(label):
        return CATEGORIES.get(str(label).strip().lower())

    main_raw = parsed.get("main")
    if isinstance(main_raw, list):
        main_raw = main_raw[0] if main_raw else None
    main = normalise(main_raw)

    sub_raw = parsed.get("sub") or []
    if isinstance(sub_raw, str):
        sub_raw = [sub_raw]
    sub = [normalise(s) for s in sub_raw]

    unrecognised = [
        raw for raw, mapped in [(main_raw, main)] + list(zip(sub_raw, sub))
        if raw is not None and mapped is None
    ]
    problem = f"unrecognised label(s): {unrecognised}" if unrecognised else None
    return main, [s for s in sub if s], problem


def annotate(job, key, prompt_parts, rotations, model, max_tokens, retries=4):
    qid, text, draw = job
    preamble, blocks, closing = prompt_parts
    order  = rotations[draw % len(rotations)]
    system = preamble + "\n\n" + "\n\n".join(blocks[i] for i in order) + "\n\n" + closing

    payload = {
        "model":      model,
        "max_tokens": max_tokens,
        "system":     [{"type": "text", "text": system,
                        "cache_control": {"type": "ephemeral"}}],
        "messages":   [{"role": "user", "content": text}],
    }
    request = urllib.request.Request(
        API_URL, data=json.dumps(payload).encode(),
        headers={"x-api-key": key, "anthropic-version": "2023-06-01",
                 "content-type": "application/json"},
    )
    record = {"qid": qid, "draw": draw, "model": model, "rotation": order}

    for attempt in range(retries):
        try:
            with urllib.request.urlopen(request, timeout=180) as response:
                body = json.load(response)
            reply = next(c["text"] for c in body["content"] if c.get("type") == "text")
            main, sub, problem = parse_labels(reply.strip())
            usage = body.get("usage", {})
            return {**record, "main": main, "sub": sub, "error": problem,
                    "raw": reply.strip() if problem else None,
                    "input_tokens":       usage.get("input_tokens"),
                    "output_tokens":      usage.get("output_tokens"),
                    "cache_read_tokens":  usage.get("cache_read_input_tokens"),
                    "cache_write_tokens": usage.get("cache_creation_input_tokens")}
        except urllib.error.HTTPError as err:
            if err.code == 400:      # malformed request — retrying will not help
                return {**record, "main": None, "sub": [],
                        "error": f"HTTP 400: {err.read()[:200].decode('utf8', 'replace')}"}
        except Exception as err:     # noqa: BLE001 - network/parse, retry then record
            if attempt == retries - 1:
                return {**record, "main": None, "sub": [], "error": repr(err)[:200]}
    return {**record, "main": None, "sub": [], "error": "exhausted retries"}


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    add_question_arguments(parser)
    parser.add_argument("--output", required=True, help="JSONL, one record per draw")
    parser.add_argument("--model",      default="claude-opus-5")
    parser.add_argument("--prompt",     default=PROMPT_PATH,
                        help="prompt file, for A/B testing prompt variants")
    parser.add_argument("--draws",      type=int, default=3, help="annotations per question")
    parser.add_argument("--rotations",  type=int, default=5, help="distinct category orders")
    parser.add_argument("--max-tokens", type=int, default=3000,
                        help="must cover the thinking block on models that emit one")
    parser.add_argument("--workers",    type=int, default=8)
    args = parser.parse_args()

    key          = read_api_key()
    prompt_parts = load_prompt_parts(args.prompt)
    rotations    = build_rotations(len(prompt_parts[1]), args.rotations)
    questions    = load_questions(args)
    jobs = [(q["qid"], q["text"], draw) for q in questions for draw in range(args.draws)]

    print(f"{len(questions)} questions x {args.draws} draws = {len(jobs)} calls ({args.model})",
          flush=True)
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        results = list(pool.map(lambda job: annotate(job, key, prompt_parts, rotations,
                                                     args.model, args.max_tokens), jobs))

    os.makedirs(os.path.dirname(args.output) or ".", exist_ok=True)
    with open(args.output, "w", encoding="utf-8") as out:
        for record in results:
            out.write(json.dumps(record, ensure_ascii=False) + "\n")

    failed = [r for r in results if r["error"]]
    tokens_in  = sum(r.get("input_tokens")  or 0 for r in results)
    tokens_out = sum(r.get("output_tokens") or 0 for r in results)
    cached     = sum(r.get("cache_read_tokens") or 0 for r in results)
    print(f"wrote {args.output}")
    print(f"  failures: {len(failed)}")
    print(f"  tokens: {tokens_in:,} in ({cached:,} from cache), {tokens_out:,} out")
    for record in failed[:5]:
        print("   ", record["error"])


if __name__ == "__main__":
    main()
