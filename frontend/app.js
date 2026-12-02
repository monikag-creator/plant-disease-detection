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
const video = $("#cameraVideo");
const cameraPlaceholder = $("#cameraPlaceholder");
const cameraPreview = $("#cameraCapturedPreview");
const captureCanvas = $("#captureCanvas");

let selectedFile = null;
let previewUrl = null;
let capturedUrl = null;
let cameraStream = null;
let resultPayload = null;

function setError(message = "") {
  errorMessage.textContent = message;
  errorMessage.hidden = !message;
}

function bytesLabel(size) {
  return size < 1024 * 1024 ? `${Math.max(1, Math.round(size / 1024))} KB` : `${(size / (1024 * 1024)).toFixed(1)} MB`;
}

function releasePreviewUrls() {
  if (previewUrl) URL.revokeObjectURL(previewUrl);
  if (capturedUrl) URL.revokeObjectURL(capturedUrl);
  previewUrl = null;
  capturedUrl = null;
}

function clearSelection() {
  selectedFile = null;
  fileInput.value = "";
  releasePreviewUrls();
  previewImage.removeAttribute("src");
  cameraPreview.removeAttribute("src");
  cameraPreview.hidden = true;
  previewCard.hidden = true;
  dropzone.hidden = false;
  analyzeButton.disabled = true;
  $("#selectionSummary").hidden = true;
  resultsSection.hidden = true;
  resultPayload = null;
  setError("");
}

function selectImage(file, source = "upload") {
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

  releasePreviewUrls();
  selectedFile = file;
  previewUrl = URL.createObjectURL(file);
  previewImage.src = previewUrl;
  fileName.textContent = file.name;
  fileSize.textContent = `${bytesLabel(file.size)} · Ready to analyze`;
  previewCard.hidden = source !== "upload";
  dropzone.hidden = source === "camera";
  if (source === "camera") {
    capturedUrl = previewUrl;
    cameraPreview.src = capturedUrl;
    cameraPreview.hidden = false;
    video.hidden = true;
    cameraPlaceholder.hidden = true;
  }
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
  try { localStorage.setItem("plantdoc-theme", theme); } catch { /* Storage may be unavailable in private contexts. */ }
}

function initTheme() {
  let savedTheme = "light";
  try { savedTheme = localStorage.getItem("plantdoc-theme") || "light"; } catch { /* Use the light theme. */ }
  setTheme(savedTheme === "dark" ? "dark" : "light");
}

function switchTab(panelId) {
  const isCamera = panelId === "cameraPanel";
  clearSelection();
  stopCamera();
  document.querySelectorAll(".tab").forEach((tab) => {
    const active = tab.dataset.panel === panelId;
    tab.classList.toggle("active", active);
    tab.setAttribute("aria-selected", String(active));
    tab.tabIndex = active ? 0 : -1;
  });
  $("#uploadPanel").hidden = isCamera;
  $("#cameraPanel").hidden = !isCamera;
  if (isCamera) {
    video.hidden = false;
    cameraPreview.hidden = true;
    cameraPlaceholder.hidden = false;
  }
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
  const foundPlants = detections.length > 0;
  detectionList.hidden = !foundPlants;
  noDetection.hidden = foundPlants;
  $("#detectionCount").textContent = `${detections.length} ${detections.length === 1 ? "detection" : "detections"}`;

  const hasDiseaseTerm = detections.some((item) => item.disease_name && item.disease_name !== "Not specified by class label");
  const badge = $("#healthBadge");
  badge.textContent = foundPlants ? (hasDiseaseTerm ? "Diseased" : "Healthy") : "No plant found";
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
    addChip(chips, "Plant", detection.plant_name || "Not parsed");
    addChip(chips, "Disease", detection.disease_name || "Not specified");

    const track = document.createElement("div");
    track.className = "confidence-track";
    const bar = document.createElement("i");
    bar.style.setProperty("--confidence", `${Math.max(0, Math.min(100, detection.confidence * 100))}%`);
    track.append(bar);

    const bbox = detection.bbox;
    const coordinates = document.createElement("div");
    coordinates.className = "bbox-text";
    coordinates.textContent = `Box · (${bbox.x1.toFixed(0)}, ${bbox.y1.toFixed(0)}) to (${bbox.x2.toFixed(0)}, ${bbox.y2.toFixed(0)}) px`;
    card.append(titleRow, chips, track, coordinates);
    detectionList.append(card);
  }

  if (foundPlants) {
    const first = detections[0];
    const condition = first.disease_name && first.disease_name !== "Not specified by class label";
    $("#tipsTitle").textContent = condition ? first.disease_name : `${first.plant_name} leaf`;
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
    setError(error.message || "Could not reach the plant analysis service. Please try again.");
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

async function startCamera() {
  setError("");
  if (!navigator.mediaDevices?.getUserMedia) {
    setError("Live camera is unavailable here. Open the app on localhost or use Upload image.");
    return;
  }
  try {
    cameraStream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: "environment" } }, audio: false });
    video.srcObject = cameraStream;
    video.hidden = false;
    cameraPreview.hidden = true;
    cameraPlaceholder.hidden = true;
    await video.play();
    $("#captureButton").disabled = false;
    $("#startCameraButton").disabled = true;
    $("#stopCameraButton").hidden = false;
  } catch (error) {
    const message = error.name === "NotAllowedError" ? "Camera access was blocked. Allow access in your browser or upload an image instead." : "Could not start the camera. Try uploading an image instead.";
    setError(message);
  }
}

function stopCamera() {
  if (cameraStream) cameraStream.getTracks().forEach((track) => track.stop());
  cameraStream = null;
  if (video) video.srcObject = null;
  if ($("#captureButton")) $("#captureButton").disabled = true;
  if ($("#startCameraButton")) $("#startCameraButton").disabled = false;
  if ($("#stopCameraButton")) $("#stopCameraButton").hidden = true;
}

function captureImage() {
  if (!video.videoWidth || !video.videoHeight) {
    setError("The camera is still starting. Wait a moment, then capture again.");
    return;
  }
  captureCanvas.width = video.videoWidth;
  captureCanvas.height = video.videoHeight;
  captureCanvas.getContext("2d").drawImage(video, 0, 0);
  captureCanvas.toBlob((blob) => {
    if (!blob) {
      setError("Could not capture that frame. Please try again.");
      return;
    }
    const file = new File([blob], `plant-camera-${Date.now()}.jpg`, { type: "image/jpeg" });
    stopCamera();
    selectImage(file, "camera");
  }, "image/jpeg", .93);
}

function resetForNewAnalysis() {
  clearSelection();
  const activePanel = document.querySelector('.tab[aria-selected="true"]')?.dataset.panel;
  if (activePanel === "cameraPanel") switchTab("cameraPanel");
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
dropzone.addEventListener("click", () => fileInput.click());
dropzone.addEventListener("keydown", (event) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); fileInput.click(); } });
fileInput.addEventListener("change", () => selectImage(fileInput.files?.[0]));
$("#removeButton").addEventListener("click", clearSelection);
analyzeButton.addEventListener("click", analyzeImage);
$("#analyzeAnother").addEventListener("click", resetForNewAnalysis);
$("#startCameraButton").addEventListener("click", startCamera);
$("#captureButton").addEventListener("click", captureImage);
$("#stopCameraButton").addEventListener("click", () => { stopCamera(); cameraPlaceholder.hidden = false; video.hidden = true; });
document.querySelectorAll(".image-view").forEach((button) => button.addEventListener("click", () => showImageView(button.dataset.view)));

for (const eventName of ["dragenter", "dragover"]) dropzone.addEventListener(eventName, (event) => { event.preventDefault(); dropzone.classList.add("dragging"); });
for (const eventName of ["dragleave", "drop"]) dropzone.addEventListener(eventName, (event) => { event.preventDefault(); dropzone.classList.remove("dragging"); });
dropzone.addEventListener("drop", (event) => selectImage(event.dataTransfer.files?.[0]));
window.addEventListener("beforeunload", stopCamera);
fetch("/api/health").then((response) => { if (!response.ok) throw new Error(); }).catch(() => setError("The analysis service is offline. Start the PlantDoc AI backend, then reload this page."));
