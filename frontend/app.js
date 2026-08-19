const API_URL = '/predict';
const CURVE_FAT_LOSS_VALUES = Array.from({ length: 21 }, (_, index) => index * 0.5);
const FAT_LOSS_REFERENCE_MIN = -2.2;
const FAT_LOSS_REFERENCE_MAX = 9.5;

const form = document.querySelector('#calculator-form');
const calculateButton = document.querySelector('#calculate-button');
const statusText = document.querySelector('#calculation-status');
const probabilityText = document.querySelector('#probability');
const warningBox = document.querySelector('#api-warning');
const inputSummary = document.querySelector('#input-summary');
const inputSummaryValues = document.querySelector('#input-summary-values');
const variationSection = document.querySelector('#variation-section');
const variationValues = document.querySelector('#variation-values');
const modelName = document.querySelector('#model-name');
const chartNote = document.querySelector('#chart-note');
const chartTooltip = document.querySelector('#chart-tooltip');
const canvas = document.querySelector('#response-chart');

let calculationInProgress = false;
let currentCurve = [];

if (new URLSearchParams(window.location.search).get('screenshot') === '1') {
  document.body.classList.add('screenshot-mode');
}

function readInputs() {
  const fields = [
    ['age', '#age'],
    ['amh', '#amh'],
    ['infertility_duration', '#duration'],
    ['waist_baseline', '#waist'],
    ['fat_loss_percent', '#fat-loss'],
  ];
  const values = {};
  for (const [name, selector] of fields) {
    const input = document.querySelector(selector);
    const value = Number(input.value);
    if (input.value.trim() === '' || !Number.isFinite(value)) {
      throw new Error('Please enter a numeric value for every field.');
    }
    values[name] = value;
  }
  return values;
}

async function requestPrediction(inputs) {
  let response;
  try {
    response = await fetch(API_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(inputs),
    });
  } catch {
    throw new Error('Prediction service is unavailable. Please start the local prediction API and try again.');
  }

  let payload;
  try {
    payload = await response.json();
  } catch {
    throw new Error('Prediction service returned an unreadable response. Please try again.');
  }
  if (!response.ok) {
    throw new Error(payload.error || 'The prediction request could not be completed.');
  }
  return payload;
}

function formatInput(value, decimals) {
  return Number(value).toLocaleString(undefined, { maximumFractionDigits: decimals });
}

function formatPercent(probability) {
  return `${(probability * 100).toFixed(1)}%`;
}

function displayResult(result, inputs) {
  probabilityText.textContent = result.predicted_percentage;
  modelName.textContent = result.model;
  inputSummaryValues.innerHTML = '';
  const summaryRows = [
    ['Age', `${formatInput(inputs.age, 1)} years`],
    ['AMH', `${formatInput(inputs.amh, 2)} ng/mL`],
    ['Infertility duration', `${formatInput(inputs.infertility_duration, 1)} months`],
    ['Baseline waist', `${formatInput(inputs.waist_baseline, 1)} cm`],
    ['Fat loss', `${formatInput(inputs.fat_loss_percent, 1)}%`],
  ];
  summaryRows.forEach(([label, value]) => {
    const row = document.createElement('div');
    const term = document.createElement('dt');
    const definition = document.createElement('dd');
    term.textContent = label;
    definition.textContent = value;
    row.append(term, definition);
    inputSummaryValues.append(row);
  });
  inputSummary.hidden = false;

  if (result.model_variation) {
    const variation = result.model_variation;
    variationValues.textContent = `Range: ${formatPercent(variation.minimum_MI_probability)}–${formatPercent(variation.maximum_MI_probability)} · SD: ${(variation.SD_MI_probability * 100).toFixed(1)}%`;
    variationSection.hidden = false;
  } else {
    variationSection.hidden = true;
  }

  const apiWarning = Array.isArray(result.warning) && result.warning.length > 0;
  const beyondCentralReferenceRange = inputs.fat_loss_percent < FAT_LOSS_REFERENCE_MIN || inputs.fat_loss_percent > FAT_LOSS_REFERENCE_MAX;
  if (apiWarning) {
    warningBox.textContent = 'One or more inputs fall outside the observed range of the model development cohort. This prediction involves extrapolation and should be interpreted cautiously.';
    warningBox.hidden = false;
  } else if (beyondCentralReferenceRange) {
    warningBox.textContent = 'Fat loss is beyond the central 95% reference range of the model development cohort (−2.2% to 9.5%). The prediction should be interpreted cautiously.';
    warningBox.hidden = false;
  } else {
    warningBox.hidden = true;
  }
}

function drawEmptyChart() {
  const context = canvas.getContext('2d');
  context.clearRect(0, 0, canvas.width, canvas.height);
  context.fillStyle = '#61717e';
  context.font = '18px Inter, Arial, sans-serif';
  context.textAlign = 'center';
  context.fillText('Patient-specific response curve will appear after calculation.', canvas.width / 2, canvas.height / 2);
  context.textAlign = 'start';
}

function chartGeometry(curve) {
  const pad = { top: 42, right: 38, bottom: 70, left: 78 };
  const plotWidth = canvas.width - pad.left - pad.right;
  const plotHeight = canvas.height - pad.top - pad.bottom;
  const values = curve.map((point) => point.probability * 100);
  const rawMin = Math.min(...values);
  const rawMax = Math.max(...values);
  const padding = Math.max(2, (rawMax - rawMin) * 0.2);
  const yMin = Math.max(0, rawMin - padding);
  const yMax = Math.min(100, rawMax + padding);
  return {
    pad,
    x: (value) => pad.left + (value / 10) * plotWidth,
    y: (value) => pad.top + (1 - (value - yMin) / (yMax - yMin || 1)) * plotHeight,
    plotWidth,
    plotHeight,
    yMin,
    yMax,
  };
}

function drawChart(curve, selectedLoss, selectedProbability) {
  const context = canvas.getContext('2d');
  const { pad, x, y, yMin, yMax } = chartGeometry(curve);
  context.clearRect(0, 0, canvas.width, canvas.height);
  context.font = '16px Inter, Arial, sans-serif';

  context.fillStyle = '#f6f0dc';
  context.fillRect(x(FAT_LOSS_REFERENCE_MAX), pad.top, x(10) - x(FAT_LOSS_REFERENCE_MAX), canvas.height - pad.top - pad.bottom);
  context.fillStyle = '#856a2a';
  context.font = '12px Inter, Arial, sans-serif';
  context.fillText('Beyond central 95% reference range', x(FAT_LOSS_REFERENCE_MAX) - 130, pad.top + 17);

  context.font = '16px Inter, Arial, sans-serif';
  context.fillStyle = '#61717e';
  context.strokeStyle = '#d7e0e5';
  context.lineWidth = 1;
  for (let index = 0; index <= 4; index += 1) {
    const tick = yMin + ((yMax - yMin) * index) / 4;
    context.beginPath();
    context.moveTo(pad.left, y(tick));
    context.lineTo(canvas.width - pad.right, y(tick));
    context.stroke();
    context.fillText(`${tick.toFixed(0)}%`, 19, y(tick) + 5);
  }
  [0, 2, 4, 6, 8, 10].forEach((tick) => context.fillText(String(tick), x(tick) - 5, canvas.height - 38));
  context.fillText('Fat loss (%)', canvas.width / 2 - 37, canvas.height - 10);
  context.save();
  context.translate(20, canvas.height / 2 + 48);
  context.rotate(-Math.PI / 2);
  context.fillText('Predicted probability (%)', 0, 0);
  context.restore();

  context.beginPath();
  curve.forEach((point, index) => {
    if (index === 0) context.moveTo(x(point.fatLoss), y(point.probability * 100));
    else context.lineTo(x(point.fatLoss), y(point.probability * 100));
  });
  context.strokeStyle = '#147d75';
  context.lineWidth = 4;
  context.stroke();

  if (selectedLoss >= 0 && selectedLoss <= 10 && Number.isFinite(selectedProbability)) {
    context.setLineDash([5, 5]);
    context.strokeStyle = '#176b98';
    context.lineWidth = 1.5;
    context.beginPath();
    context.moveTo(x(selectedLoss), pad.top);
    context.lineTo(x(selectedLoss), y(selectedProbability * 100));
    context.stroke();
    context.setLineDash([]);
    context.fillStyle = '#176b98';
    context.beginPath();
    context.arc(x(selectedLoss), y(selectedProbability * 100), 7, 0, Math.PI * 2);
    context.fill();
    context.font = '700 14px Inter, Arial, sans-serif';
    context.fillText(formatPercent(selectedProbability), Math.min(x(selectedLoss) + 11, canvas.width - 64), y(selectedProbability * 100) - 12);
  }
}

function showChartTooltip(event) {
  if (currentCurve.length === 0) return;
  const bounds = canvas.getBoundingClientRect();
  const scaleX = canvas.width / bounds.width;
  const xCoordinate = (event.clientX - bounds.left) * scaleX;
  const { x } = chartGeometry(currentCurve);
  const nearest = currentCurve.reduce((best, point) => (
    Math.abs(x(point.fatLoss) - xCoordinate) < Math.abs(x(best.fatLoss) - xCoordinate) ? point : best
  ));
  chartTooltip.textContent = `Fat loss: ${nearest.fatLoss.toFixed(1)}% · Predicted probability: ${formatPercent(nearest.probability)}`;
  chartTooltip.style.left = `${Math.min(Math.max(event.clientX - bounds.left + 14, 10), bounds.width - 195)}px`;
  chartTooltip.style.top = `${Math.max(event.clientY - bounds.top - 42, 8)}px`;
  chartTooltip.hidden = false;
}

canvas.addEventListener('mousemove', showChartTooltip);
canvas.addEventListener('mouseleave', () => { chartTooltip.hidden = true; });

async function calculate(event) {
  event.preventDefault();
  if (calculationInProgress) return;

  let inputs;
  try {
    inputs = readInputs();
  } catch (error) {
    statusText.textContent = error.message;
    return;
  }

  calculationInProgress = true;
  calculateButton.disabled = true;
  calculateButton.querySelector('span').textContent = 'Calculating...';
  statusText.textContent = 'Calculating prediction...';
  warningBox.hidden = true;
  chartTooltip.hidden = true;

  try {
    const primaryRequest = requestPrediction(inputs);
    const curveRequests = CURVE_FAT_LOSS_VALUES.map(async (fatLoss) => {
      const result = await requestPrediction({ ...inputs, fat_loss_percent: fatLoss });
      return { fatLoss, probability: result.predicted_probability };
    });
    const [result, curve] = await Promise.all([primaryRequest, Promise.all(curveRequests)]);
    currentCurve = curve;
    displayResult(result, inputs);
    drawChart(curve, inputs.fat_loss_percent, result.predicted_probability);
    chartNote.textContent = inputs.fat_loss_percent > 10 || inputs.fat_loss_percent < 0
      ? 'The entered fat loss value lies outside the displayed 0–10% curve. These are model-based predictions and should not be interpreted as causal treatment effects.'
      : 'These are model-based predictions and should not be interpreted as causal treatment effects.';
    statusText.textContent = 'Prediction and patient-specific response curve calculated.';
  } catch (error) {
    statusText.textContent = error.message || 'The prediction request could not be completed.';
    chartNote.textContent = 'No response curve was shown because a required API request failed.';
  } finally {
    calculationInProgress = false;
    calculateButton.disabled = false;
    calculateButton.querySelector('span').textContent = 'Calculate prediction';
  }
}

form.addEventListener('submit', calculate);
drawEmptyChart();
