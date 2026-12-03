# PlantDoc AI — YOLO Plant Disease Detection

A plant disease detection system built using a fine-tuned **YOLO model** that identifies plant diseases from leaf images and provides confidence scores and annotated detections.

**Live Demo:** https://plant-disease-detection-9ogx.onrender.com

## Problem Statement

Plant diseases can reduce crop health and productivity, while manual identification is time-consuming and requires agricultural expertise. An automated image-based detection system can provide fast preliminary disease screening and support timely decision-making.

## Tech Stack

- **Language:** Python
- **Deep Learning:** PyTorch / Ultralytics YOLO
- **Model:** YOLO26n
- **Backend:** Python
- **Frontend:** HTML, CSS, JavaScript
- **Deployment:** Render
- **Version Control:** Git / GitHub

## Approach

1. Prepared and validated a PlantDoc-based dataset containing **2,218 images and 30 classes**.
2. Applied preprocessing and dataset analysis before training.
3. Fine-tuned a pretrained **YOLO26n** model for plant disease detection.
4. Evaluated the model using precision, recall, and mAP metrics.
5. Integrated the trained `best.pt` checkpoint with a Python backend.
6. Built a responsive web interface for image upload, photo capture, and live camera prediction.
7. Deployed the complete prototype using Render.

## Business Solution

PlantDoc AI can support **farmers, agricultural support teams, and AgriTech applications** by providing quick preliminary plant disease screening from images. It can also serve as a foundation for mobile-based crop monitoring and automated agricultural assistance.

## Results

Preliminary baseline, trained for 12 epochs.

| Metric | Score |
|---|---:|
| Precision | 44.61% |
| Recall | 40.22% |
| mAP@50 | 39.87% |
| mAP@50–95 | 27.13% |
| Classes | 30 |

## Limitations

- Accuracy is modest: this is an early baseline, not a production model.
- Trained on a small real-world dataset, so some classes are detected better than others.
- For research and demonstration only. It is not a substitute for professional agricultural diagnosis.

## Prototype

**Live Demo:** https://plant-disease-detection-9ogx.onrender.com
*(Hosted on Render's free tier, so the first load after idle time can take up to a minute.)*

**GitHub:** https://github.com/monikag-creator/plant-disease-detection

## How to Run

```bash
git clone https://github.com/monikag-creator/plant-disease-detection.git
cd plant-disease-detection
pip install -r requirements.txt
python backend/app.py
```

Open `http://127.0.0.1:8000`

## Author

**Monika G** — [LinkedIn](https://www.linkedin.com/in/monika-g-4a2904388) | [GitHub](https://github.com/monikag-creator)
