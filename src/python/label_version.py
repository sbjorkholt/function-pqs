"""
Which prompt version the labels, models and predictions belong to.

Everything that depends on the annotation prompt lives in data/annotation/<version>/;
see src/r/label_version.R for the layout. Override the default with the
LABEL_VERSION environment variable, e.g.

    LABEL_VERSION=v2 python src/python/annotate_batch.py submit ...
"""
import os

LABEL_VERSION  = os.environ.get("LABEL_VERSION", "v1")
QUESTIONS_PATH = os.path.join("data", "annotation", "questions.jsonl")


def version_path(*parts):
    """Path under data/annotation/<version>/."""
    return os.path.join("data", "annotation", LABEL_VERSION, *parts)


PROMPT_PATH = version_path("prompt.md")
