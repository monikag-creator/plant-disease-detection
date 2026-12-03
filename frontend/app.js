const $ = (selector) => document.querySelector(selector);
const fileInput = $("#fileInput");
const dropzone = $("#dropzone");
const previewCard = $("#previewCard");
const previewImage = $("#previewImage");
const fileName = $("#fileName");
const fileSize = $("#fileSize");
const analyzeButton = $("#analyzeButton");
const loadingState = $("#loadingState");
const errorMessage = $("#errorMessage");
const resultsSection = $("#results");
const detectionList = $("#detectionList");
const noDetection = $("#noDetection");
const captureVideo = $("#captureVideo");
const capturePreview = $("#capturePreview");
const capturePlaceholder = $("#capturePlaceholder");
const takePhotoButton = $("#takePhotoButton");

let selectedFile = null;
let previewUrl = null;
let resultPayload = null;
let captureStream = null;
let captureRunId = 0;
let captureStarting = false;
let captureBusy = false;
let capturePhotoUrl = null;

function setError(message = "") {
  errorMessage.textContent = message;
  errorMessage.hidden = !message;
}

function bytesLabel(size) {
  return size < 1024 * 1024 ? `${Math.max(1, Math.round(size / 1024))} KB` : `${(size / (1024 * 1024)).toFixed(1)} MB`;
}

function releasePreviewUrl() {
  if (previewUrl) URL.revokeObjectURL(previewUrl);
  previewUrl = null;
}

function clearCapturePreview() {
  if (capturePhotoUrl) URL.revokeObjectURL(capturePhotoUrl);
  capturePhotoUrl = null;
  capturePreview.removeAttribute("src");
  capturePreview.hidden = true;
  $("#retakePhotoButton").hidden = true;
}

function clearSelection() {
  selectedFile = null;
  fileInput.value = "";
  releasePreviewUrl();
  clearCapturePreview();
  previewImage.removeAttribute("src");
  previewCard.hidden = true;
  dropzone.hidden = false;
  analyzeButton.disabled = true;
  $("#selectionSummary").hidden = true;
  resultsSection.hidden = true;
  resultPayload = null;
  setError("");
}

function selectImage(file) {
  setError("");
  if (!file) return;
  if (!/^image\/(jpeg|png|webp|bmp)$/.test(file.type)) {
    setError("That file format is not supported. Choose a JPG, PNG, WebP, or BMP image.");
    return;
  }
  if (file.size > 12 * 1024 * 1024) {
    setError("This image is over 12 MB. Choose an image smaller than 12 MB.");
    return;
  }

  releasePreviewUrl();
  selectedFile = file;
  previewUrl = URL.createObjectURL(file);
  previewImage.src = previewUrl;
  fileName.textContent = file.name;
  fileSize.textContent = `${bytesLabel(file.size)} · Ready to analyze`;
  previewCard.hidden = false;
  dropzone.hidden = true;
  const summary = $("#selectionSummary");
  summary.hidden = false;
  $("#selectedSourceName").textContent = file.name;
  analyzeButton.disabled = false;
  resultsSection.hidden = true;
}

function setTheme(theme) {
  document.documentElement.dataset.theme = theme;
  const isDark = theme === "dark";
  $("#themeToggle").setAttribute("aria-label", `Switch to ${isDark ? "light" : "dark"} mode`);
  document.querySelector('meta[name="theme-color"]').content = isDark ? "#101b15" : "#f7faf6";
  try { localStorage.setItem("plantdoc-theme", theme); } catch { /* Storage may be unavailable. */ }
}

function initTheme() {
  let savedTheme = "light";
  try { savedTheme = localStorage.getItem("plantdoc-theme") || "light"; } catch { /* Use the light theme. */ }
  setTheme(savedTheme === "dark" ? "dark" : "light");
}

function switchTab(panelId) {
  const isCapture = panelId === "capturePanel";
  clearSelection();
  stopCaptureCamera();
  document.querySelectorAll(".tab").forEach((tab) => {
    const active = tab.dataset.panel === panelId;
    tab.classList.toggle("active", active);
    tab.setAttribute("aria-selected", String(active));
    tab.tabIndex = active ? 0 : -1;
  });
  document.querySelectorAll(".tab-panel").forEach((panel) => {
    panel.hidden = panel.id !== panelId;
  });
  analyzeButton.hidden = isCapture;
  if (isCapture) startCaptureCamera();
}

function addChip(container, caption, value) {
  const chip = document.createElement("span");
  chip.className = "result-chip";
  const label = document.createElement("b");
  label.textContent = `${caption}:`;
  chip.append(label, document.createTextNode(` ${value}`));
  container.append(chip);
}

function renderDetections(detections) {
  detectionList.replaceChildren();
  const hasDetections = detections.length > 0;
  detectionList.hidden = !hasDetections;
  noDetection.hidden = hasDetections;
  $("#detectionCount").textContent = `${detections.length} ${detections.length === 1 ? "detection" : "detections"}`;
  const hasDiseaseTerm = detections.some((item) => item.disease_name && item.disease_name !== "Not specified by class label");
  const badge = $("#healthBadge");
  badge.textContent = hasDetections ? (hasDiseaseTerm ? "Diseased" : "Healthy") : "No disease detected";
  badge.classList.toggle("diseased", hasDiseaseTerm);

  for (const detection of detections) {
    const card = document.createElement("article");
    card.className = "detection-card";
    const titleRow = document.createElement("div");
    titleRow.className = "detection-card-title";
    const title = document.createElement("strong");
    title.textContent = detection.class_name;
    const confidence = document.createElement("span");
    confidence.className = "confidence-label";
    confidence.textContent = `${(detection.confidence * 100).toFixed(1)}%`;
    titleRow.append(title, confidence);
    const chips = document.createElement("div");
    chips.className = "chips";
    addChip(chips, "Disease", detection.disease_name || "Not specified");
    const track = document.createElement("div");
    track.className = "confidence-track";
    const bar = document.createElement("i");
    bar.style.setProperty("--confidence", `${Math.max(0, Math.min(100, detection.confidence * 100))}%`);
    track.append(bar);
    const bbox = detection.bbox || detection;
    const coordinates = document.createElement("div");
    coordinates.className = "bbox-text";
    coordinates.textContent = `Box · (${bbox.x1.toFixed(0)}, ${bbox.y1.toFixed(0)}) to (${bbox.x2.toFixed(0)}, ${bbox.y2.toFixed(0)}) px`;
    card.append(titleRow, chips, track, coordinates);
    detectionList.append(card);
  }

  if (hasDetections) {
    const first = detections[0];
    const condition = first.disease_name && first.disease_name !== "Not specified by class label";
    $("#tipsTitle").textContent = condition ? first.disease_name : "Detected class";
    $("#tipsDescription").textContent = condition
      ? `The model matched visible features to “${first.disease_name}”. This is a model class label, not a confirmed diagnosis.`
      : `The model returned “${first.class_name}”. No disease term is specified in this class label.`;
  } else {
    $("#tipsTitle").textContent = "No disease class detected";
    $("#tipsDescription").textContent = "No target class passed the model confidence threshold for this image.";
  }
}

async function analyzeImage() {
  if (!selectedFile) return;
  setError("");
  analyzeButton.disabled = true;
  loadingState.hidden = false;
  resultsSection.hidden = true;
  const formData = new FormData();
  formData.append("image", selectedFile, selectedFile.name);
  try {
    const response = await fetch("/api/predict", { method: "POST", body: formData });
    const payload = await response.json();
    if (!response.ok) throw new Error(payload.error || "The model could not analyze this image.");
    if (!payload.original_image || !payload.annotated_image || !Array.isArray(payload.detections)) {
      throw new Error("The inference service returned an incomplete result. Please try again.");
    }
    resultPayload = payload;
    $("#resultFilename").textContent = payload.filename;
    renderDetections(payload.detections);
    showImageView("annotated");
    resultsSection.hidden = false;
    resultsSection.scrollIntoView({ behavior: "smooth", block: "start" });
  } catch (error) {
    const message = error.message || "Could not reach the plant analysis service. Please try again.";
    setError(message);
    if (document.querySelector('.tab[aria-selected="true"]')?.dataset.panel === "capturePanel") {
      $("#captureStatus").textContent = message;
    }
  } finally {
    loadingState.hidden = true;
    analyzeButton.disabled = !selectedFile;
  }
}

function showImageView(view) {
  if (!resultPayload) return;
  $("#resultImage").src = view === "annotated" ? resultPayload.annotated_image : resultPayload.original_image;
  $("#resultImage").alt = view === "annotated" ? "YOLO image annotated with real model bounding boxes" : "Original uploaded plant image";
  document.querySelectorAll(".image-view").forEach((button) => button.classList.toggle("active", button.dataset.view === view));
}

function releaseCaptureStream() {
  if (captureStream) captureStream.getTracks().forEach((track) => track.stop());
  captureStream = null;
  captureVideo.pause();
  captureVideo.srcObject = null;
  captureVideo.hidden = true;
}

function stopCaptureCamera({ clearPhoto = true, message = "Camera is off" } = {}) {
  captureRunId += 1;
  captureStarting = false;
  captureBusy = false;
  releaseCaptureStream();
  takePhotoButton.hidden = true;
  takePhotoButton.disabled = true;
  $("#cancelCaptureButton").hidden = true;
  $("#openCaptureCameraButton").hidden = false;
  if (clearPhoto) clearCapturePreview();
  capturePlaceholder.hidden = Boolean(capturePhotoUrl);
  $("#capturePlaceholderTitle").textContent = "Ready for one photo";
  $("#capturePlaceholderText").textContent = "Choose Capture image to open the camera, then take a single photo.";
  $("#captureStatus").textContent = message;
}

async function startCaptureCamera() {
  setError("");
  if (captureStarting || captureStream) return;
  if (!navigator.mediaDevices?.getUserMedia) {
    const message = "Camera access requires HTTPS or localhost. Open this app through the HTTPS development server.";
    setError(message);
    $("#capturePlaceholderTitle").textContent = "Secure camera access required";
    $("#capturePlaceholderText").textContent = "Use the HTTPS development URL, then select Capture image again.";
    $("#captureStatus").textContent = message;
    $("#openCaptureCameraButton").hidden = false;
    return;
  }

  const runId = ++captureRunId;
  captureStarting = true;
  captureBusy = false;
  clearCapturePreview();
  $("#openCaptureCameraButton").hidden = true;
  $("#cancelCaptureButton").hidden = false;
  capturePlaceholder.hidden = false;
  $("#capturePlaceholderTitle").textContent = "Requesting camera access";
  $("#capturePlaceholderText").textContent = "Allow access to take one plant photo.";
  $("#captureStatus").textContent = "Waiting for camera permission…";
  try {
    const stream = await navigator.mediaDevices.getUserMedia({
      video: { facingMode: { ideal: "environment" }, width: { ideal: 1280 }, height: { ideal: 720 } },
      audio: false,
    });
    if (runId !== captureRunId) {
      stream.getTracks().forEach((track) => track.stop());
      return;
    }
    captureStream = stream;
    captureVideo.srcObject = stream;
    captureVideo.hidden = false;
    await captureVideo.play();
    if (runId !== captureRunId) return;
    captureStarting = false;
    capturePlaceholder.hidden = true;
    takePhotoButton.hidden = false;
    takePhotoButton.disabled = !captureVideo.videoWidth || !captureVideo.videoHeight;
    $("#captureFrame").style.aspectRatio = captureVideo.videoWidth && captureVideo.videoHeight
      ? `${captureVideo.videoWidth} / ${captureVideo.videoHeight}`
      : "16 / 9";
    captureVideo.addEventListener("loadedmetadata", () => {
      if (runId === captureRunId && captureVideo.videoWidth && captureVideo.videoHeight) {
        $("#captureFrame").style.aspectRatio = `${captureVideo.videoWidth} / ${captureVideo.videoHeight}`;
        takePhotoButton.disabled = false;
      }
    }, { once: true });
    $("#captureStatus").textContent = "Camera ready. Frame the leaf and take one photo.";
    for (const track of stream.getTracks()) {
      track.addEventListener("ended", () => {
        if (runId === captureRunId && captureStream === stream) {
          stopCaptureCamera({ message: "Camera stopped. Select Open camera to try again." });
          setError("The camera stream ended before a photo was taken.");
        }
      }, { once: true });
    }
  } catch (error) {
    if (runId !== captureRunId) return;
    captureStarting = false;
    releaseCaptureStream();
    takePhotoButton.hidden = true;
    $("#cancelCaptureButton").hidden = true;
    $("#openCaptureCameraButton").hidden = false;
    capturePlaceholder.hidden = false;
    const message = error.name === "NotAllowedError" || error.name === "PermissionDeniedError"
      ? "Camera access was blocked. Allow camera access in your browser and try again."
      : error.name === "NotFoundError"
        ? "No camera was found on this device."
        : "Could not start the camera. Check browser permissions and try again.";
    $("#capturePlaceholderTitle").textContent = "Camera unavailable";
    $("#capturePlaceholderText").textContent = message;
    $("#captureStatus").textContent = message;
    setError(message);
  }
}

function captureSinglePhoto() {
  if (captureBusy || !captureStream || !captureVideo.videoWidth || !captureVideo.videoHeight) return;
  captureBusy = true;
  takePhotoButton.disabled = true;
  $("#captureStatus").textContent = "Capturing one frame…";
  const runId = captureRunId;
  const canvas = document.createElement("canvas");
  const maxDimension = 1600;
  const scale = Math.min(1, maxDimension / Math.max(captureVideo.videoWidth, captureVideo.videoHeight));
  canvas.width = Math.max(1, Math.round(captureVideo.videoWidth * scale));
  canvas.height = Math.max(1, Math.round(captureVideo.videoHeight * scale));
  try {
    canvas.getContext("2d", { alpha: false }).drawImage(captureVideo, 0, 0, canvas.width, canvas.height);
  } catch {
    captureBusy = false;
    takePhotoButton.disabled = false;
    $("#captureStatus").textContent = "Could not capture the frame. Try again.";
    return;
  }

  // Freeze exactly the one drawn frame and release the device before encoding/upload.
  releaseCaptureStream();
  takePhotoButton.hidden = true;
  $("#cancelCaptureButton").hidden = true;
  capturePlaceholder.hidden = true;
  $("#captureStatus").textContent = "Photo captured. Preparing analysis…";
  canvas.toBlob((blob) => {
    if (runId !== captureRunId) return;
    captureBusy = false;
    if (!blob) {
      $("#captureStatus").textContent = "Could not prepare the photo. Select Retake photo to try again.";
      $("#retakePhotoButton").hidden = false;
      return;
    }
    const photo = new File([blob], `plant-capture-${Date.now()}.jpg`, { type: "image/jpeg" });
    clearCapturePreview();
    capturePhotoUrl = URL.createObjectURL(blob);
    capturePreview.src = capturePhotoUrl;
    capturePreview.hidden = false;
    $("#retakePhotoButton").hidden = false;
    $("#captureStatus").textContent = "Photo captured. Running real YOLO analysis…";
    if (photo.size > 12 * 1024 * 1024) {
      $("#captureStatus").textContent = "This photo is larger than the 12 MB analysis limit. Retake it closer to the leaf.";
      setError("Captured photo exceeds the 12 MB upload limit. Retake the photo to continue.");
      return;
    }
    selectedFile = photo;
    analyzeButton.disabled = false;
    $("#selectionSummary").hidden = false;
    $("#selectedSourceName").textContent = photo.name;
    resultsSection.hidden = true;
    analyzeImage();
  }, "image/jpeg", 0.9);
}

function retakePhoto() {
  selectedFile = null;
  analyzeButton.disabled = true;
  $("#selectionSummary").hidden = true;
  resultsSection.hidden = true;
  clearCapturePreview();
  startCaptureCamera();
}

function resetForNewAnalysis() {
  clearSelection();
  const activePanel = document.querySelector('.tab[aria-selected="true"]')?.dataset.panel;
  if (activePanel === "capturePanel") switchTab(activePanel);
  $("#analyzer").scrollIntoView({ behavior: "smooth", block: "start" });
}

initTheme();
$("#themeToggle").addEventListener("click", () => setTheme(document.documentElement.dataset.theme === "dark" ? "light" : "dark"));
document.querySelectorAll(".tab").forEach((tab) => tab.addEventListener("click", () => switchTab(tab.dataset.panel)));
document.querySelectorAll(".tab").forEach((tab, index, tabs) => tab.addEventListener("keydown", (event) => {
  if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
  event.preventDefault();
  const next = tabs[(index + (event.key === "ArrowRight" ? 1 : -1) + tabs.length) % tabs.length];
  next.focus();
  switchTab(next.dataset.panel);
}));
$("#chooseButton").addEventListener("click", (event) => { event.stopPropagation(); fileInput.click(); });
$("#selectFileButton").addEventListener("click", () => fileInput.click());
dropzone.addEventListener("click", () => fileInput.click());
dropzone.addEventListener("keydown", (event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); fileInput.click(); } });
fileInput.addEventListener("change", () => selectImage(fileInput.files?.[0]));
$("#removeButton").addEventListener("click", clearSelection);
analyzeButton.addEventListener("click", analyzeImage);
$("#analyzeAnother").addEventListener("click", resetForNewAnalysis);
takePhotoButton.addEventListener("click", captureSinglePhoto);
$("#openCaptureCameraButton").addEventListener("click", startCaptureCamera);
$("#retakePhotoButton").addEventListener("click", retakePhoto);
$("#cancelCaptureButton").addEventListener("click", () => stopCaptureCamera({ message: "Camera paused. Choose Open camera or another mode." }));
$("#captureBackButton").addEventListener("click", () => switchTab("uploadPanel"));
document.querySelectorAll(".image-view").forEach((button) => button.addEventListener("click", () => showImageView(button.dataset.view)));
for (const eventName of ["dragenter", "dragover"]) dropzone.addEventListener(eventName, (event) => { event.preventDefault(); dropzone.classList.add("dragging"); });
for (const eventName of ["dragleave", "drop"]) dropzone.addEventListener(eventName, (event) => { event.preventDefault(); dropzone.classList.remove("dragging"); });
dropzone.addEventListener("drop", (event) => selectImage(event.dataTransfer.files?.[0]));

fetch("/api/health").then((response) => { if (!response.ok) throw new Error(); }).catch(() => setError("The analysis service is offline. Start the PlantDoc AI backend, then reload this page."));
