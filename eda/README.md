# PlantDoc Dataset EDA

Read-only analysis of C:\Users\monika\plant disease detection\dataset. No dataset files were changed. Seed: 42.

## Summary

- Images: 2218; label files: 2218; annotations: 7550; classes: 30.
- train: 1583 images, 1583 labels, 5641 boxes; objects/image mean 3.563, range 0 to 42.
- valid: 396 images, 396 labels, 1455 boxes; objects/image mean 3.674, range 0 to 32.
- test: 239 images, 239 labels, 454 boxes; objects/image mean 1.9, range 0 to 12.

### Classes

- Apple Scab Leaf
- Apple leaf
- Apple rust leaf
- Bell_pepper leaf spot
- Bell_pepper leaf
- Blueberry leaf
- Cherry leaf
- Corn Gray leaf spot
- Corn leaf blight
- Corn rust leaf
- Peach leaf
- Potato leaf early blight
- Potato leaf late blight
- Potato leaf
- Raspberry leaf
- Soyabean leaf
- Soybean leaf
- Squash Powdery mildew leaf
- Strawberry leaf
- Tomato Early blight leaf
- Tomato Septoria leaf spot
- Tomato leaf bacterial spot
- Tomato leaf late blight
- Tomato leaf mosaic virus
- Tomato leaf yellow virus
- Tomato leaf
- Tomato mold leaf
- Tomato two spotted spider mites leaf
- grape leaf black rot
- grape leaf

## Problems and integrity

- Missing labels: 0; unreadable images: 0; invalid annotations: 0; malformed rows: 0.
- Empty labels: 10; these may intentionally represent negative images.
- Images without annotations from missing/empty labels: 10.
- YAML paths: path=C:/Users/monika/plant disease detection/dataset; train=train/images; val=valid/images; test=test/images.

## Duplicates

- Exact duplicate image extra copies: 0; duplicate groups: 0.
- Exact duplicate label extra copies: 9; duplicate groups: 1. Identical empty labels can share hashes.

## Class balance

- Annotation counts per class: minimum 2; maximum 740; mean 251.67; max/min ratio 370.
- Least represented: Tomato two spotted spider mites leaf (2), Potato leaf early blight (11), Soybean leaf (15), Corn Gray leaf spot (71), Corn rust leaf (114).
- Most represented: Strawberry leaf (390), Raspberry leaf (427), Peach leaf (530), Blueberry leaf (705), Tomato leaf (740).

## Outliers and correlations

- IQR outlier records: 2528; review candidates, not automatic errors.
- Image resolution: all 2,218 images are 416x416; correlations involving constant width/height are undefined.
- Strongest per-image aggregate correlations: mean box width vs area r=0.935; mean box height vs area r=0.890; mean box height vs width r=0.756. These are descriptive relationships.
- Largest object counts: 42 in train, 32 in valid, and 12 in test. IQR flags are dominated by box area (887), width (609), height (447), aspect ratio (357), and object count (195); flags can overlap on the same sample.
Correlations use per-image aggregate features only; no raw-pixel correlation was calculated. See correlation_matrix.csv and correlation_heatmap.svg.

## Readiness and recommendations

- Structurally ready for YOLO data loading; review statistical outliers and class imbalance before training.
Review duplicates, outliers and annotation samples manually. Do not automatically remove samples.
Preserve the held-out test split.

CSV reports are in reports/; plots are in plots/; annotated examples are in plots/annotation_samples/.
