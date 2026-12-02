"""Parse PlantDoc class labels into their literal plant and disease parts.

The parser only transforms the class name returned by the trained model. It does
not infer a disease independently, and leaves unspecified labels explicitly so.
"""
from __future__ import annotations

import re


# Plant prefixes represented in dataset/data.yaml, longest names first.
PLANT_PREFIXES = (
    "bell_pepper",
    "blueberry",
    "raspberry",
    "strawberry",
    "soyabean",
    "soybean",
    "tomato",
    "squash",
    "potato",
    "cherry",
    "peach",
    "grape",
    "apple",
    "corn",
)


def parse_class_name(class_name: str) -> dict[str, str]:
    """Return plant/disease strings derived only from a dataset class label."""
    normalized = re.sub(r"[_\s]+", " ", class_name).strip()
    lower = normalized.casefold()
    for prefix in PLANT_PREFIXES:
        plant_label = prefix.replace("_", " ")
        if lower == plant_label or lower.startswith(plant_label + " "):
            remainder = normalized[len(plant_label):].strip()
            # Several PlantDoc labels put the object word before its condition
            # ("Tomato leaf late blight"). Keep "leaf spot" as a disease phrase.
            if remainder.casefold().startswith("leaf ") and remainder.casefold() != "leaf spot":
                remainder = remainder[5:].strip()
            # A final "leaf" describes the annotated object, not a disease.
            remainder = re.sub(r"(?:^\s*leaf|\s+leaf)$", "", remainder, flags=re.IGNORECASE).strip()
            return {
                "plant": plant_label.title(),
                "disease": remainder.title() if remainder else "Not specified by class label",
            }
    return {"plant": "Not parsed", "disease": "Not specified by class label"}
