"""
Run the annotation over the Batch API: half the price of the Messages API, with
results inside 24 hours (usually much sooner).

Three subcommands:
    submit  build the requests, validate them, and send the batch
    status  poll a submitted batch
    fetch   download results and write them in the same JSONL schema
            src/python/annotate_with_claude.py produces

Because a mistake here is expensive, `submit --dry-run` builds and validates
everything, prices it from live token counts, and sends nothing. Run that first.
A real submit refuses to proceed if a batch record already exists for the output
path, so an accidental repeat cannot silently double the bill. The record is kept
in a batches/ folder next to the output.

    python src/python/annotate_batch.py submit \
        --sample main --output data/annotation/v1/labels.jsonl \
        --draws 5 --dry-run
"""

import argparse
import json
import os
import re
import sys
import urllib.request
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from annotate_with_claude import (add_question_arguments, build_rotations, load_prompt_parts,
                                  load_questions, parse_labels, read_api_key, PROMPT_PATH)

BATCH_URL = "https://api.anthropic.com/v1/messages/batches"
COUNT_URL = "https://api.anthropic.com/v1/messages/count_tokens"

# Claude Opus 5, USD per million tokens. Batch is half of standard; a cache read
# is a tenth of base input. See platform.claude.com/docs/en/about-claude/pricing
PRICES = {
    "claude-opus-5":   {"input": 5.0,  "output": 25.0},
    "claude-sonnet-5": {"input": 2.0,  "output": 10.0},
}
BATCH_DISCOUNT = 0.5
CACHE_READ_MULTIPLIER = 0.1
CACHE_WRITE_MULTIPLIER = {"5m": 1.25, "1h": 2.0}

# Measured on the 600-call persona test: Opus 5 emits a thinking block, so output
# runs far above the ~40 tokens of JSON that come back.
MEASURED_OUTPUT_TOKENS = 250


def api_request(url, key, payload=None, method=None):
    request = urllib.request.Request(
        url,
        data=json.dumps(payload).encode() if payload is not None else None,
        headers={"x-api-key": key, "anthropic-version": "2023-06-01",
                 "content-type": "application/json"},
        method=method,
    )
    with urllib.request.urlopen(request, timeout=300) as response:
        return json.load(response)


def build_requests(questions, prompt_parts, rotations, model, max_tokens, draws,
                   cache_ttl="1h", draw_start=0):
    """
    Ordered draw-major, so every request sharing a category rotation is contiguous.
    Each rotation is a distinct cacheable prefix; interleaving them (question-major)
    would change the prefix on every request and never hit the cache.

    cache_ttl "1h" costs 2x base on a write against 1.25x for the 5-minute default,
    but a batch can sit queued for over an hour and a 5-minute entry expires long
    before the next request using it runs — and a miss still pays to write.
    """
    preamble, blocks, closing = prompt_parts
    requests = []
    # custom_id is the question's position in the input file, not its qid: the API
    # restricts it to ^[a-zA-Z0-9_-]{1,64}$ and Norwegian initials carry Å and Ø.
    # cmd_submit stores the qid list in the batch record so fetch can map back.
    for draw in range(draw_start, draw_start + draws):
        for index, question in enumerate(questions):
            order = rotations[draw % len(rotations)]
            system = preamble + "\n\n" + "\n\n".join(blocks[i] for i in order) + "\n\n" + closing
            system_block = {"type": "text", "text": system}
            if cache_ttl != "none":
                system_block["cache_control"] = {"type": "ephemeral", "ttl": cache_ttl}
            requests.append({
                "custom_id": f"{index}-{draw}",
                "params": {
                    "model":      model,
                    "max_tokens": max_tokens,
                    "system":     [system_block],
                    "messages":   [{"role": "user", "content": question["text"]}],
                },
            })
    return requests


def validate(requests, questions, draws):
    """Everything that would waste money if it were wrong."""
    problems = []
    if len(requests) != len(questions) * draws:
        problems.append(f"expected {len(questions) * draws} requests, built {len(requests)}")

    ids = [r["custom_id"] for r in requests]
    if len(set(ids)) != len(ids):
        problems.append(f"{len(ids) - len(set(ids))} duplicate custom_ids")
    illegal = [i for i in ids if not re.fullmatch(r"[a-zA-Z0-9_-]{1,64}", i)]
    if illegal:
        problems.append(f"{len(illegal)} custom_ids break ^[a-zA-Z0-9_-]{{1,64}}$, "
                        f"e.g. {illegal[:3]}")

    empty = [q["qid"] for q in questions if not q.get("text", "").strip()]
    if empty:
        problems.append(f"{len(empty)} questions with empty text, e.g. {empty[:3]}")

    orders = {tuple(json.dumps(r["params"]["system"])[:80] for r in requests[:1])}
    if not requests[0]["params"]["system"][0]["text"].strip():
        problems.append("empty system prompt")

    if len(requests) > 100_000:
        problems.append(f"{len(requests)} requests exceeds the 100,000 batch limit")
    size_mb = len(json.dumps({"requests": requests}).encode()) / 1e6
    if size_mb > 256:
        problems.append(f"payload {size_mb:.0f} MB exceeds the 256 MB batch limit")
    return problems, size_mb


def price(requests, questions, key, model, cache_ttl="1h", sample_size=25):
    """Cost projection from live token counts on a sample of the real requests."""
    step = max(1, len(questions) // sample_size)
    sampled = questions[::step][:sample_size]
    system = requests[0]["params"]["system"][0]["text"]

    counts = []
    for question in sampled:
        counts.append(api_request(COUNT_URL, key, {
            "model": model,
            "system": [{"type": "text", "text": system}],
            "messages": [{"role": "user", "content": question["text"]}],
        })["input_tokens"])
    mean_input = sum(counts) / len(counts)

    system_only = api_request(COUNT_URL, key, {
        "model": model, "system": [{"type": "text", "text": system}],
        "messages": [{"role": "user", "content": "x"}],
    })["input_tokens"]
    mean_question = mean_input - system_only

    rates = PRICES[model]
    n = len(requests)
    question_input = mean_question * n * rates["input"] / 1e6
    output         = MEASURED_OUTPUT_TOKENS * n * rates["output"] / 1e6
    system_base    = system_only * n * rates["input"] / 1e6

    if cache_ttl == "none":
        # No cache_control at all: every request pays base input, no spread.
        best = worst = (system_base + question_input + output) * BATCH_DISCOUNT
    else:
        # Best case: one write per rotation, every other request a read.
        # Worst case: every request misses and therefore pays to write, which is
        # more expensive than not declaring a cache at all.
        best  = (system_base * CACHE_READ_MULTIPLIER
                 + question_input + output) * BATCH_DISCOUNT
        worst = (system_base * CACHE_WRITE_MULTIPLIER[cache_ttl]
                 + question_input + output) * BATCH_DISCOUNT
    if system_only < 512:
        print(f"WARNING: system prompt is {system_only} tokens, below Opus 5's "
              f"512-token cache minimum — it will not cache and no error is raised")
    return {"mean_input_tokens": mean_input, "system_tokens": system_only,
            "mean_question_tokens": mean_question, "requests": n,
            "cost_if_cached": best, "cost_if_no_cache_hits": worst}


def batch_record_path(output):
    """<folder of the output>/batches/<output name without extension>.batch.json"""
    name = os.path.splitext(os.path.basename(output))[0]
    return os.path.join(os.path.dirname(output), "batches", name + ".batch.json")


def cmd_submit(args):
    key = read_api_key()
    record_path = batch_record_path(args.output)
    if os.path.exists(record_path) and not args.dry_run:
        sys.exit(f"A batch record already exists at {record_path}.\n"
                 f"Refusing to submit again — delete it deliberately if you mean to re-run.")

    questions = load_questions(args)
    prompt_parts = load_prompt_parts(args.prompt)
    rotations = build_rotations(len(prompt_parts[1]), args.rotations)
    requests = build_requests(questions, prompt_parts, rotations, args.model,
                              args.max_tokens, args.draws, args.cache_ttl, args.draw_start)

    problems, size_mb = validate(requests, questions, args.draws)
    print(f"questions      {len(questions):,}")
    print(f"draws          {args.draws} starting at {args.draw_start} "
          f"(rotations {[args.draw_start + d for d in range(args.draws)]})")
    print(f"requests       {len(requests):,}")
    print(f"payload        {size_mb:.1f} MB")
    print(f"model          {args.model}   max_tokens {args.max_tokens}")
    print(f"prompt         {args.prompt}")

    estimate = price(requests, questions, key, args.model, args.cache_ttl)
    print(f"\ntokens/request input {estimate['mean_input_tokens']:.0f} "
          f"(system {estimate['system_tokens']:.0f} + question {estimate['mean_question_tokens']:.0f}), "
          f"output ~{MEASURED_OUTPUT_TOKENS}")
    prefixes = len({args.draw_start + d for d in range(args.draws)} & set(range(args.rotations))) \
               or min(args.draws, args.rotations)
    print(f"cache          ttl={args.cache_ttl}, {prefixes} distinct prefix(es), draw-major order")
    if args.cache_ttl == "none":
        print(f"projected cost {estimate['cost_if_cached']:.2f} USD (no caching, no spread)")
    else:
        print(f"projected cost {estimate['cost_if_cached']:.2f} USD if the prefix caches, "
              f"{estimate['cost_if_no_cache_hits']:.2f} USD if every request misses and writes")

    if problems:
        print("\nVALIDATION FAILED:")
        for problem in problems:
            print("  -", problem)
        sys.exit(1)
    print("\nvalidation passed")

    if args.dry_run:
        print("dry run — nothing submitted")
        return

    response = api_request(BATCH_URL, key, {"requests": requests})
    record = {"batch_id": response["id"], "output": args.output,
              "draw_start": args.draw_start, "cache_ttl": args.cache_ttl,
              "submitted_at": datetime.now(timezone.utc).isoformat(),
              "model": args.model, "draws": args.draws, "requests": len(requests),
              "input": args.input, "prompt": args.prompt,
              "projected_cost_usd": round(estimate["cost_if_cached"], 2),
              "qids": [q["qid"] for q in questions]}
    os.makedirs(os.path.dirname(record_path) or ".", exist_ok=True)
    json.dump(record, open(record_path, "w"), indent=2)
    print(f"\nsubmitted: {response['id']}")
    print(f"record:    {record_path}")


def cmd_status(args):
    key = read_api_key()
    record = json.load(open(batch_record_path(args.output)))
    batch = api_request(f"{BATCH_URL}/{record['batch_id']}", key)
    print(f"batch  {batch['id']}")
    print(f"status {batch['processing_status']}")
    print(f"counts {json.dumps(batch['request_counts'])}")
    if batch.get("results_url"):
        print("results are ready — run `fetch`")


def cmd_cancel(args):
    """Stop a batch that is still processing. Requests already sent to the model
    may still return and be billed; those never sent are not charged."""
    key = read_api_key()
    record = json.load(open(batch_record_path(args.output)))
    batch = api_request(f"{BATCH_URL}/{record['batch_id']}/cancel", key, payload={})
    print(f"batch  {batch['id']}")
    print(f"status {batch['processing_status']}")
    print(f"counts {json.dumps(batch['request_counts'])}")


def cmd_fetch(args):
    key = read_api_key()
    record = json.load(open(batch_record_path(args.output)))
    batch = api_request(f"{BATCH_URL}/{record['batch_id']}", key)
    if not batch.get("results_url"):
        sys.exit(f"not ready: {batch['processing_status']} {json.dumps(batch['request_counts'])}")

    request = urllib.request.Request(batch["results_url"],
                                     headers={"x-api-key": key, "anthropic-version": "2023-06-01"})
    written = failed = 0
    tokens = {"input": 0, "output": 0, "cache_read": 0, "cache_write": 0}
    with urllib.request.urlopen(request, timeout=600) as response, \
         open(args.output, "w", encoding="utf-8") as out:
        for line in response:
            entry = json.loads(line)
            index, _, draw = entry["custom_id"].rpartition("-")
            qid = record["qids"][int(index)]
            result = entry["result"]
            if result["type"] != "succeeded":
                out.write(json.dumps({"qid": qid, "draw": int(draw), "model": record["model"],
                                      "main": None, "sub": [],
                                      "error": result["type"]}, ensure_ascii=False) + "\n")
                failed += 1
                continue
            message = result["message"]
            text = next((c["text"] for c in message["content"] if c.get("type") == "text"), "")
            main, sub, problem = parse_labels(text.strip())
            usage = message.get("usage", {})
            tokens["input"]      += usage.get("input_tokens") or 0
            tokens["output"]     += usage.get("output_tokens") or 0
            tokens["cache_read"]  += usage.get("cache_read_input_tokens") or 0
            tokens["cache_write"] += usage.get("cache_creation_input_tokens") or 0
            out.write(json.dumps({"qid": qid, "draw": int(draw), "model": record["model"],
                                  "main": main, "sub": sub, "error": problem,
                                  "raw": text.strip() if problem else None},
                                 ensure_ascii=False) + "\n")
            written += 1
            failed += bool(problem)
    rates = PRICES[record["model"]]
    write_multiplier = CACHE_WRITE_MULTIPLIER.get(record.get("cache_ttl", "5m"), 1.25)
    cost = ((tokens["input"] * rates["input"]
             + tokens["cache_read"]  * rates["input"] * CACHE_READ_MULTIPLIER
             + tokens["cache_write"] * rates["input"] * write_multiplier
             + tokens["output"] * rates["output"]) / 1e6) * BATCH_DISCOUNT
    total_input = tokens["input"] + tokens["cache_read"] + tokens["cache_write"]
    hit_rate = tokens["cache_read"] / total_input if total_input else 0
    print(f"wrote {written:,} records to {args.output} ({failed} with problems)")
    print(f"tokens: {tokens['input']:,} uncached in, {tokens['cache_read']:,} cache reads, "
          f"{tokens['cache_write']:,} cache writes, {tokens['output']:,} out")
    print(f"cache hit rate: {hit_rate:.0%} of input tokens")
    print(f"actual cost: {cost:.2f} USD  ({cost/max(written,1):.4f} per request)")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    for name, function in [("submit", cmd_submit), ("status", cmd_status),
                           ("fetch", cmd_fetch), ("cancel", cmd_cancel)]:
        p = sub.add_parser(name)
        p.add_argument("--output", required=True)
        p.set_defaults(function=function)
        if name == "submit":
            add_question_arguments(p)
            p.add_argument("--prompt", default=PROMPT_PATH)
            p.add_argument("--model", default="claude-opus-5")
            p.add_argument("--draws", type=int, default=5)
            p.add_argument("--rotations", type=int, default=5)
            p.add_argument("--max-tokens", type=int, default=3000)
            p.add_argument("--draw-start", type=int, default=0,
                           help="first draw index; run draws one batch at a time by "
                                "advancing this and keeping --draws 1")
            p.add_argument("--cache-ttl", default="1h", choices=["5m", "1h", "none"])
            p.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    args.function(args)


if __name__ == "__main__":
    main()
