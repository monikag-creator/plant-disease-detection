# PlantDoc AI

PlantDoc AI is a local portfolio prototype for exploring leaf detections from a
trained YOLO26n baseline. The browser interface is served by the Python backend;
uploaded images are sent to the local Ultralytics model and are not stored.

## Run locally

From the project root in PowerShell:

```powershell
& .\.venv\Scripts\python.exe backend\app.py
```

Open <http://127.0.0.1:8000>. The Python server serves the static HTML, CSS, and
JavaScript frontend and exposes `/api/health` and `/api/predict`. No separate
frontend build or package installation is required.

The backend loads `models/best.pt`, uses the production class list in
`src/class_names.py`, and runs CPU inference at 640 pixels. It does not need the
training dataset at runtime. The UI displays the original upload,
Ultralytics' annotated image, confidence scores, and model bounding boxes.
Plant/disease labels are parsed from the model's exact class name; unspecified
disease descriptors remain explicitly unspecified.

The baseline was trained for 12 completed epochs. Its validation results are
preliminary: precision 44.61%, recall 40.22%, mAP50 39.87%, and mAP50-95 27.13%.
Ten empty-label images remain unresolved, including eight previously flagged as
potential missing annotations. This prototype is not a substitute for
professional agricultural diagnosis.

## Deployment configuration

The backend binds to `0.0.0.0` by default and accepts `PLANTDOC_HOST` and
`PLANTDOC_PORT` (or `PORT`) overrides. Optional `PLANTDOC_MODEL_PATH` and
`PLANTDOC_FRONTEND_DIR` variables can point to the checkpoint and static
frontend when the project is deployed in a different layout. Keep `models/best.pt`
with the application; it is intentionally retained by `.gitignore`.
