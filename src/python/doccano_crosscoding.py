"""
Set up blind coding rounds in a local doccano.

A study is one coding round: the cross-coding of the 200 held-out questions
(src/r/draw_crosscoding_sample.R) or the lame-duck check
(src/r/draw_lameduck_sample.R). Each study has one doccano project per coder.
Each project holds the study's sample in that coder's own order
(<study dir>/coder_order.csv) and nothing but the question text: no metadata
reaches doccano. The link from a doccano example back to a question therefore
lives in <study dir>/doccano_examples.csv. Separate projects keep every coder's
order fixed, and no coder can see another coder's labels. Project names are
what coders see, so they say nothing about a study's design.

The labels mirror the LLM task: one `main` and zero to three `sub` per question,
with the Norwegian category names. doccano cannot enforce that, so the rules
have to be checked when the codes come back.

    python src/python/doccano_crosscoding.py setup
    python src/python/doccano_crosscoding.py setup --coders solvebjo
    python src/python/doccano_crosscoding.py setup --study lameduck
    python src/python/doccano_crosscoding.py pull [--study lameduck]

`pull` writes every label in a study's coder projects to <study dir>/<labels file>,
one row per label, with who set it, when, and when and by whom the question was
ticked done. It reads doccano's database read-only, so the server need not run.

doccano itself runs from ../doccano (start it with ../doccano/local/run.sh). The
admin login is read from DOCCANO_USER and DOCCANO_PASSWORD, falling back to the
`admin` line of ../doccano/local/credentials.
"""

import argparse
import csv
import json
import os
import sqlite3
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone

DOCCANO_URL   = "http://127.0.0.1:8000"
CREDENTIALS   = "../doccano/local/credentials"
DATABASE      = "../doccano/local/db.sqlite3"

# prefix: doccano project names are <prefix>-<coder>
STUDIES = {
    "crosscoding": {"dir": "data/crosscoding", "sample": "crosscoding_sample.csv",
                    "labels": "crosscoding_labels.csv", "prefix": "crosscoding"},
    "lameduck":    {"dir": "data/lameduck_coding", "sample": "lameduck_sample.csv",
                    "labels": "lameduck_labels.csv", "prefix": "round2"},
}


def study_paths(study):
    s = STUDIES[study]
    return {"sample":   os.path.join(s["dir"], s["sample"]),
            "order":    os.path.join(s["dir"], "coder_order.csv"),
            "codebook": os.path.join(s["dir"], "codebook.md"),
            "mapping":  os.path.join(s["dir"], "doccano_examples.csv"),
            "labels":   os.path.join(s["dir"], s["labels"]),
            "prefix":   s["prefix"]}

# Codebook order. Main labels are saturated, sub labels a pale tint of the same
# hue, so the function and the slot can both be read off a label at a glance.
# Shortcuts follow keyboard columns: a category's main key is a digit and its
# sub key the letter below it. Single keys only, because doccano's text
# classification page binds the suffix key and ignores any ctrl/shift prefix.
CATEGORIES = [
    ("Ansvarliggjøring",             "#b0413e", "#f2d4d3", "1", "q"),
    ("Informasjonsinnhenting",       "#2f6690", "#d4e3ef", "2", "w"),
    ("Personlig representasjon",     "#3a7d44", "#d6ead9", "3", "e"),
    ("Partipolitisk representasjon", "#7a5195", "#e4d9ec", "4", "r"),
    ("Obstruksjon",                  "#8a6d1d", "#efe5c8", "5", "t"),
]

MAPPING_FIELDS = ["coder", "user_id", "project_id", "position", "rowkey",
                  "example_id", "set_up_at"]

# Category codes used in the rest of the pipeline
CODES = {"Ansvarliggjøring": "account", "Informasjonsinnhenting": "infogather",
         "Personlig representasjon": "persrep", "Partipolitisk representasjon": "partyrep",
         "Obstruksjon": "obstruct"}

LABEL_FIELDS = ["coder", "position", "rowkey", "qid", "example_id", "slot", "category",
                "label_raw", "labelled_by", "labelled_at", "label_updated_at",
                "done_at", "done_by", "n_ticks", "pulled_at"]


def project_name(coder, prefix):
    return f"{prefix}-{coder}"


def read_admin_login():
    user, password = os.environ.get("DOCCANO_USER"), os.environ.get("DOCCANO_PASSWORD")
    if user and password:
        return user, password
    if os.path.exists(CREDENTIALS):
        for line in open(CREDENTIALS, encoding="utf-8"):
            name, _, secret = line.rstrip("\n").partition("\t")
            if name == "admin":
                return name, secret
    sys.exit(f"No admin login: set DOCCANO_USER/DOCCANO_PASSWORD or add it to {CREDENTIALS}")


def api(method, path, token=None, payload=None):
    headers = {"Content-Type": "application/json", "Accept": "application/json"}
    if token:
        headers["Authorization"] = f"Token {token}"
    request = urllib.request.Request(
        DOCCANO_URL + path, method=method, headers=headers,
        data=json.dumps(payload).encode() if payload is not None else None,
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            body = response.read()
            return json.loads(body) if body else None
    except urllib.error.HTTPError as err:
        sys.exit(f"{method} {path} -> HTTP {err.code}: {err.read()[:300].decode('utf8', 'replace')}")
    except urllib.error.URLError as err:
        sys.exit(f"cannot reach doccano at {DOCCANO_URL} ({err.reason}); is ../doccano/local/run.sh running?")


def login():
    user, password = read_admin_login()
    return api("POST", "/v1/auth/login/", payload={"username": user, "password": password})["key"]


def existing_projects(token):
    projects, offset = [], 0
    while True:
        page = api("GET", f"/v1/projects?limit=100&offset={offset}", token)
        projects += page["results"]
        if not page["next"]:
            return {p["name"]: p["id"] for p in projects}
        offset += 100


def cmd_setup(args):
    paths  = study_paths(args.study)
    sample = {row["rowkey"]: row for row in csv.DictReader(open(paths["sample"], encoding="utf-8"))}
    order  = list(csv.DictReader(open(paths["order"], encoding="utf-8")))
    codebook = open(paths["codebook"], encoding="utf-8").read()

    coders = args.coders or list(dict.fromkeys(row["coder"] for row in order))
    unknown = set(coders) - {row["coder"] for row in order}
    if unknown:
        sys.exit(f"no order drawn for {sorted(unknown)}; add them to CODERS in "
                 f"the study's draw script and rerun it")

    token    = login()
    users    = {u["username"]: u["id"] for u in api("GET", "/v1/users", token)}
    roles    = {r["name"]: r["id"] for r in api("GET", "/v1/roles", token)}
    projects = existing_projects(token)

    # Refuse rather than duplicate: a second project for a coder would split
    # their codes across two places.
    clashes = [c for c in coders if project_name(c, paths["prefix"]) in projects]
    if clashes:
        sys.exit(f"projects already exist for {clashes}. Delete them in doccano "
                 f"deliberately if you mean to set them up again.")
    missing = [c for c in coders if c not in users]
    if missing:
        sys.exit(f"no doccano user for {missing}; create them first "
                 f"(../doccano/local/run.sh manage shell)")

    new_file = not os.path.exists(paths["mapping"])
    with open(paths["mapping"], "a", encoding="utf-8", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=MAPPING_FIELDS)
        if new_file:
            writer.writeheader()

        for coder in coders:
            set_up_at = datetime.now(timezone.utc).isoformat(timespec="seconds")
            project = api("POST", "/v1/projects", token, {
                "resourcetype":                      "TextClassificationProject",
                "project_type":                      "DocumentClassification",
                "name":                              project_name(coder, paths["prefix"]),
                "description":                       f"Blind coding of {len(sample)} written questions",
                "guideline":                         codebook,
                "single_class_classification":       False,
                "random_order":                      False,
                "collaborative_annotation":          False,
                "allow_member_to_create_label_type": False,
            })
            pid = project["id"]

            # Created in this order, which is the order doccano lists them in.
            for slot in ("main", "sub"):
                for category, strong, pale, main_key, sub_key in CATEGORIES:
                    api("POST", f"/v1/projects/{pid}/category-types", token, {
                        "text":             f"{slot}: {category}",
                        "background_color": strong if slot == "main" else pale,
                        "text_color":       "#ffffff" if slot == "main" else "#222222",
                        "suffix_key":       main_key if slot == "main" else sub_key,
                    })

            api("POST", f"/v1/projects/{pid}/members", token,
                {"user": users[coder], "role": roles["annotator"]})

            # Annotators see only examples assigned to them, listed by creation
            # time, so creating them one at a time in the drawn order is what
            # fixes the order the coder works through.
            rows = sorted((r for r in order if r["coder"] == coder), key=lambda r: int(r["position"]))
            for row in rows:
                example = api("POST", f"/v1/projects/{pid}/examples", token,
                              {"text": sample[row["rowkey"]]["text"], "meta": {}})
                api("POST", f"/v1/projects/{pid}/assignments", token,
                    {"example": example["id"], "assignee": users[coder]})
                writer.writerow({"coder": coder, "user_id": users[coder], "project_id": pid,
                                 "position": row["position"], "rowkey": row["rowkey"],
                                 "example_id": example["id"], "set_up_at": set_up_at})
            out.flush()
            print(f"{coder}: project {pid}, {len(rows)} questions, "
                  f"{2 * len(CATEGORIES)} labels")

    print(f"mapping -> {paths['mapping']}")


def utc(timestamp):
    """doccano stores UTC without an offset; write it as ISO 8601 like set_up_at"""
    return timestamp.replace(" ", "T") + "+00:00" if timestamp else ""


def cmd_pull(args):
    paths   = study_paths(args.study)
    prefix  = paths["prefix"] + "-"
    mapping = {(r["coder"], int(r["example_id"])): r
               for r in csv.DictReader(open(paths["mapping"], encoding="utf-8"))}
    qids    = {r["rowkey"]: r["qid"] for r in csv.DictReader(open(paths["sample"], encoding="utf-8"))}
    db = sqlite3.connect(f"file:{DATABASE}?mode=ro", uri=True)

    # A question can be ticked by the coder and by admin on their behalf, so
    # ticks are collapsed to the first one. Questions ticked without labels keep
    # one row with an empty label.
    rows = db.execute("""
        WITH done AS (
          SELECT s.example_id, MIN(s.confirmed_at) AS done_at,
                 GROUP_CONCAT(u.username, ' ') AS done_by, COUNT(*) AS n_ticks
          FROM examples_examplestate s JOIN auth_user u ON u.id = s.confirmed_by_id
          GROUP BY s.example_id)
        SELECT p.name, e.id, lu.username, ct.text, c.created_at, c.updated_at,
               d.done_at, d.done_by, d.n_ticks
        FROM examples_example e
        JOIN projects_project p ON p.id = e.project_id
        LEFT JOIN labels_category c ON c.example_id = e.id
        LEFT JOIN label_types_categorytype ct ON ct.id = c.label_id
        LEFT JOIN auth_user lu ON lu.id = c.user_id
        LEFT JOIN done d ON d.example_id = e.id
        WHERE substr(p.name, 1, ?) = ? AND (c.id IS NOT NULL OR d.example_id IS NOT NULL)
        ORDER BY p.name, e.id, c.created_at""", (len(prefix), prefix)).fetchall()

    pulled_at = datetime.now(timezone.utc).isoformat(timespec="seconds")
    with open(paths["labels"], "w", encoding="utf-8", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=LABEL_FIELDS)
        writer.writeheader()
        for project, example_id, user, label, created, updated, done_at, done_by, n_ticks in rows:
            coder = project.removeprefix(prefix)
            link  = mapping[(coder, example_id)]
            slot, _, category = (label or "").partition(": ")
            writer.writerow({
                "coder": coder, "position": link["position"], "rowkey": link["rowkey"],
                "qid": qids[link["rowkey"]], "example_id": example_id,
                "slot": slot, "category": CODES.get(category, ""), "label_raw": label or "",
                "labelled_by": user or "", "labelled_at": utc(created), "label_updated_at": utc(updated),
                "done_at": utc(done_at), "done_by": done_by or "", "n_ticks": n_ticks or 0,
                "pulled_at": pulled_at,
            })

    for coder in sorted({m[0] for m in mapping}):
        name  = project_name(coder, paths["prefix"])
        coded = {r[1] for r in rows if r[0] == name and r[6]}
        print(f"{coder}: {sum(r[0] == name for r in rows)} labels, {len(coded)} questions ticked")
    print(f"labels -> {paths['labels']}")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    setup = sub.add_parser("setup")
    setup.add_argument("--coders", nargs="+", help="default: every coder in coder_order.csv")
    setup.set_defaults(function=cmd_setup)
    pull = sub.add_parser("pull")
    pull.set_defaults(function=cmd_pull)
    for p in (setup, pull):
        p.add_argument("--study", choices=STUDIES, default="crosscoding")
    args = parser.parse_args()
    args.function(args)


if __name__ == "__main__":
    main()
