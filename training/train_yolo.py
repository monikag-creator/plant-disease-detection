"""Reproducible Ultralytics YOLO26n baseline for the working PlantDoc dataset.

Run from any directory with: python training/train_yolo.py
The script only reads dataset files. All generated artifacts go under outputs/yolo_baseline/.
"""

from __future__ import annotations

import csv
import argparse
import json
import hashlib
import os
import random
import shutil
import time
from datetime import datetime, timezone
from pathlib import Path

import yaml
from PIL import Image
import torch


PROJECT_ROOT = Path(__file__).resolve().parents[1]
os.environ.setdefault("YOLO_CONFIG_DIR", str(PROJECT_ROOT / "logs" / "ultralytics_config"))
from ultralytics import YOLO
from ultralytics.data import dataset as ultralytics_dataset

DATASET_YAML = PROJECT_ROOT / "dataset" / "data.yaml"
OUTPUT_ROOT = PROJECT_ROOT / "outputs" / "yolo_baseline"
PREDICTIONS_DIR = OUTPUT_ROOT / "predictions"
CACHE_DIR = OUTPUT_ROOT / "dataset_cache"
SEED = 42
MODEL_NAME = "yolo26n.pt"
IMAGE_SIZE = 640
EPOCHS = 100
PATIENCE = 20
BATCH = 8

# Ultralytics normally writes labels.cache adjacent to source labels. Redirect both
# cache reads and writes under outputs/ so training leaves the dataset read-only.
_original_cache_load = ultralytics_dataset.load_dataset_cache_file
_original_cache_save = ultralytics_dataset.save_dataset_cache_file


def _project_cache_path(source_path: Path) -> Path:
    digest = hashlib.sha256(str(source_path.resolve()).casefold().encode("utf-8")).hexdigest()[:16]
    return CACHE_DIR / f"{source_path.stem}_{digest}.cache"


def _load_project_cache(source_path: Path) -> dict:
    return _original_cache_load(_project_cache_path(source_path))


def _save_project_cache(prefix: str, source_path: Path, cache: dict, version: str) -> None:
    _original_cache_save(prefix, _project_cache_path(source_path), cache, version)


ultralytics_dataset.load_dataset_cache_file = _load_project_cache
ultralytics_dataset.save_dataset_cache_file = _save_project_cache


def load_and_validate_dataset() -> tuple[dict, list[str], dict[str, Path]]:
    """Validate YAML paths, class names, image/label pairing and YOLO rows read-only."""
    config = yaml.safe_load(DATASET_YAML.read_text(encoding="utf-8"))
    root = Path(config.get("path", DATASET_YAML.parent))
    if not root.is_absolute():
        root = (DATASET_YAML.parent / root).resolve()
    names = config.get("names")
    if isinstance(names, dict):
        names = [names[i] for i in range(len(names))]
    if not isinstance(names, list) or config.get("nc") != len(names) or len(names) != 30:
        raise ValueError(f"Expected nc=30 and 30 class names; got nc={config.get('nc')} names={len(names or [])}")

    split_dirs: dict[str, Path] = {}
    for split, key in (("train", "train"), ("valid", "val")):
        rel = config.get(key)
        if not rel:
            raise ValueError(f"data.yaml is missing the {key!r} path")
        image_dir = Path(rel)
        if not image_dir.is_absolute():
            image_dir = root / image_dir
        image_dir = image_dir.resolve()
        label_dir = image_dir.parent / "labels"
        if not image_dir.is_dir() or not label_dir.is_dir():
            raise FileNotFoundError(f"Missing {split} image or label path: {image_dir} / {label_dir}")
        split_dirs[split] = image_dir

        images = sorted(p for p in image_dir.rglob("*") if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".bmp", ".tif", ".tiff", ".webp"})
        image_by_key = {p.relative_to(image_dir).with_suffix(""): p for p in images}
        labels = {p.relative_to(label_dir).with_suffix(""): p for p in label_dir.rglob("*.txt")}
        image_keys = set(image_by_key)
        missing = sorted(image_keys - labels.keys())
        orphaned = sorted(labels.keys() - image_keys)
        if missing or orphaned:
            raise ValueError(f"{split} image/label mismatch: missing labels={len(missing)}, orphan labels={len(orphaned)}")

        for key in sorted(image_keys):
            label_path = labels[key]
            text = label_path.read_text(encoding="utf-8-sig").strip()
            if not text:
                continue
            for line_number, line in enumerate(text.splitlines(), start=1):
                fields = line.split()
                if len(fields) != 5:
                    raise ValueError(f"Malformed YOLO row: {label_path}:{line_number}")
                class_id = int(fields[0])
                coords = [float(value) for value in fields[1:]]
                if not 0 <= class_id < len(names) or any(not 0.0 <= value <= 1.0 for value in coords) or coords[2] <= 0 or coords[3] <= 0:
                    raise ValueError(f"Invalid YOLO row: {label_path}:{line_number}: {line}")
            with Image.open(image_by_key[key]) as image:
                image.verify()
    # Validate the declared test path without reading its images or labels.
    test_rel = config.get("test")
    if not test_rel:
        raise ValueError("data.yaml is missing the 'test' path")
    test_dir = Path(test_rel)
    if not test_dir.is_absolute():
        test_dir = root / test_dir
    test_dir = test_dir.resolve()
    if not test_dir.is_dir():
        raise FileNotFoundError(f"Missing test image path: {test_dir}")
    split_dirs["test"] = test_dir
    return config, names, split_dirs


def dataset_manifest() -> dict[str, tuple[int, str]]:
    """Hash dataset files so the run can assert source data remained unchanged."""
    root = DATASET_YAML.parent.resolve()
    manifest = {}
    for path in sorted(p for p in root.rglob("*") if p.is_file()):
        manifest[str(path.relative_to(root))] = (path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest())
    return manifest


def main() -> None:
    OUTPUT_ROOT.mkdir(parents=True, exist_ok=True)
    PREDICTIONS_DIR.mkdir(parents=True, exist_ok=True)
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    config, class_names, split_dirs = load_and_validate_dataset()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true", help="validate configuration and dataset without training")
    args = parser.parse_args()
    if args.check_only:
        print(f"Configuration valid: nc={config['nc']} classes={len(class_names)}")
        for split, image_dir in split_dirs.items():
            print(f"{split}: {image_dir}")
        print("Dataset preflight passed. Training was not started.")
        return
    before_dataset = dataset_manifest()
    random.seed(SEED)
    torch.manual_seed(SEED)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(SEED)
    torch.set_num_threads(max(1, min(8, os.cpu_count() or 1)))

    model = YOLO(MODEL_NAME)
    train_started = time.monotonic()
    train_results = model.train(
        data=str(DATASET_YAML),
        epochs=EPOCHS,
        imgsz=IMAGE_SIZE,
        batch=BATCH,
        workers=min(4, os.cpu_count() or 1),
        device=0 if torch.cuda.is_available() else "cpu",
        seed=SEED,
        deterministic=True,
        patience=PATIENCE,
        val=True,
        plots=True,
        save=True,
        project=str(OUTPUT_ROOT),
        name="train",
        exist_ok=True,
        cache=False,
    )
    train_seconds = time.monotonic() - train_started
    run_dir = Path(model.trainer.save_dir)
    best_weights = run_dir / "weights" / "best.pt"
    if not best_weights.is_file():
        raise FileNotFoundError(f"Training did not produce best weights: {best_weights}")
    project_best = PROJECT_ROOT / "models" / "best.pt"
    project_best.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(best_weights, project_best)

    # Final model evaluation uses validation only; test data is reserved for inference examples.
    best_model = YOLO(str(best_weights))
    validation = best_model.val(
        data=str(DATASET_YAML),
        split="val",
        imgsz=IMAGE_SIZE,
        batch=BATCH,
        device=0 if torch.cuda.is_available() else "cpu",
        plots=True,
        project=str(OUTPUT_ROOT),
        name="validation",
        exist_ok=True,
    )
    eval_dir = Path(validation.save_dir)
    per_class_csv = validation.to_csv()
    (eval_dir / "per_class_metrics.csv").write_text(per_class_csv, encoding="utf-8")

    results_csv = run_dir / "results.csv"
    with results_csv.open(newline="", encoding="utf-8") as handle:
        epochs = list(csv.DictReader(handle))
    map_key = "metrics/mAP50-95(B)"
    best_epoch = max(epochs, key=lambda row: float(row.get(map_key, 0.0))).get("epoch", "unknown") if epochs else "unknown"
    epochs_completed = len(epochs)

    test_images = sorted(p for p in split_dirs["test"].rglob("*") if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".bmp", ".tif", ".tiff", ".webp"})
    random.Random(SEED).shuffle(test_images)
    selected = test_images[:8]
    prediction_run = best_model.predict(
        source=[str(p) for p in selected],
        imgsz=IMAGE_SIZE,
        device=0 if torch.cuda.is_available() else "cpu",
        save=True,
        project=str(PREDICTIONS_DIR),
        name="test_examples",
        exist_ok=True,
    )
    after_dataset = dataset_manifest()
    if before_dataset != after_dataset:
        changed = sorted(set(before_dataset) | set(after_dataset))
        changed = [name for name in changed if before_dataset.get(name) != after_dataset.get(name)]
        raise RuntimeError(f"Dataset changed during training; changed entries: {changed[:20]}")

    metrics = {
        "model": MODEL_NAME,
        "seed": SEED,
        "best_epoch_by_validation_mAP50_95": best_epoch,
        "epochs_completed": epochs_completed,
        "train_duration_seconds": round(train_seconds, 2),
        "validation_precision": float(validation.box.mp),
        "validation_recall": float(validation.box.mr),
        "validation_map50": float(validation.box.map50),
        "validation_map50_95": float(validation.box.map),
        "test_split_images": len(test_images),
        "prediction_images": len(selected),
        "dataset_yaml": str(DATASET_YAML),
        "best_weights": str(best_weights),
        "evaluation_dir": str(eval_dir),
    }
    (OUTPUT_ROOT / "metrics.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    duration = time.strftime("%H:%M:%S", time.gmtime(train_seconds))
    report = f"""# YOLO Baseline Results

This is a baseline model. Ten empty-label images remain unresolved, including eight potential missing annotations. Therefore, these results are preliminary and should not be treated as the final model performance.

## Run

- Model: `{MODEL_NAME}` (Ultralytics detection, pretrained weights)
- Dataset config: `{DATASET_YAML}`
- Seed: {SEED}
- Image size: {IMAGE_SIZE}
- Batch: {BATCH}
- Training duration: {duration}
- Epochs completed: {epochs_completed}
- Best epoch (highest validation mAP50-95): {best_epoch}
- Best weights: `{project_best}`
- Training checkpoint copy: `{best_weights}`

## Validation metrics

These metrics use the valid split and the selected best checkpoint. The test split was not used for training, validation, or model selection.

- Precision: {validation.box.mp:.4f}
- Recall: {validation.box.mr:.4f}
- mAP50: {validation.box.map50:.4f}
- mAP50-95: {validation.box.map:.4f}
- Per-class metrics: `{eval_dir / 'per_class_metrics.csv'}`

## Outputs

- Training curves/losses and epoch metrics: `{run_dir}`
- Validation plots, confusion matrix, PR curve: `{eval_dir}`
- Test prediction examples: `{PREDICTIONS_DIR / 'test_examples'}`
- Machine-readable summary: `{OUTPUT_ROOT / 'metrics.json'}`
- Warnings/errors: see `logs/yolo_baseline_training.log`; check run completed successfully before interpreting metrics.

The unresolved empty labels and likely annotation gaps limit how these metrics should be interpreted. Review per-class results before drawing conclusions.
"""
    (OUTPUT_ROOT / "BASELINE_RESULTS.md").write_text(report, encoding="utf-8")
    print(json.dumps(metrics, indent=2))


if __name__ == "__main__":
    main()
