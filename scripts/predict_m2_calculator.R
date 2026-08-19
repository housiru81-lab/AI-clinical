# Deployment layer for frozen M2_FINAL only. This script never refits a model.

calculator_root <- function() normalizePath(getwd(), winslash = "/", mustWork = TRUE)
calculator_engine_path <- function(root = calculator_root()) file.path(root, "outputs", "modeling", "step5b", "m2_final_predictive_averaging_engine.rds")
calculator_ranges_path <- function(root = calculator_root()) file.path(root, "outputs", "modeling", "step5b", "step5b_predictor_training_ranges.csv")

load_m2_calculator_engine <- function(root = calculator_root()) {
  if (!requireNamespace("glmnet", quietly = TRUE)) stop("The glmnet package is required to call the frozen model objects.")
  path <- calculator_engine_path(root)
  if (!file.exists(path)) stop("Frozen M2 engine not found: ", path)
  engine <- readRDS(path)
  required <- c("model_name", "models", "lambda_min", "predictor_order", "outcome", "metadata")
  if (!all(required %in% names(engine))) stop("Frozen M2 engine is incomplete.")
  if (!identical(engine$model_name, "M2_FINAL") || length(engine$models) != 20L) stop("Frozen M2 engine validation failed.")
  expected <- c("age", "amh", "infertility_duration", "bodyfat_loss_pp", "waist_baseline")
  if (!identical(engine$predictor_order, expected)) stop("Unexpected frozen M2 predictor order.")
  if (length(engine$lambda_min) != 20L || any(!is.finite(engine$lambda_min))) stop("Frozen M2 lambda information is invalid.")
  engine
}

validate_scalar <- function(value, label, lower, upper) {
  value <- suppressWarnings(as.numeric(value))
  if (length(value) != 1L || !is.finite(value)) stop(label, " must be one finite numeric value.")
  if (value < lower || value > upper) stop(label, " must be within ", lower, " to ", upper, ".")
  value
}

observed_range_warnings <- function(values, ranges) {
  map <- c(age = "age", amh = "amh", infertility_duration = "infertility_duration", waist_baseline = "waist_baseline", bodyfat_loss_pp = "bodyfat_loss_pp")
  outside <- vapply(names(map), function(nm) {
    row <- ranges[ranges$predictor == map[[nm]], , drop = FALSE]
    values[[nm]] < row$min || values[[nm]] > row$max
  }, logical(1))
  if (any(outside)) "This input is outside the observed range of the model development cohort and should be interpreted cautiously." else character()
}

predict_live_birth_probability <- function(age, amh, infertility_duration, waist_baseline, fat_loss_percent, root = calculator_root()) {
  engine <- load_m2_calculator_engine(root)
  ranges <- read.csv(calculator_ranges_path(root), check.names = FALSE)
  values <- list(
    age = validate_scalar(age, "Age", 20, 45),
    amh = validate_scalar(amh, "AMH", 0, 20),
    infertility_duration = validate_scalar(infertility_duration, "Infertility duration", 0, 240),
    waist_baseline = validate_scalar(waist_baseline, "Waist", 50, 150),
    bodyfat_loss_pp = validate_scalar(fat_loss_percent, "Fat loss percent", -5, 15)
  )
  x <- matrix(
    c(values$age, values$amh, values$infertility_duration, values$bodyfat_loss_pp, values$waist_baseline),
    nrow = 1L,
    dimnames = list(NULL, engine$predictor_order)
  )
  probabilities <- vapply(engine$models, function(model) {
    as.numeric(stats::predict(model, newx = x, type = "response"))
  }, numeric(1))
  list(
    final_probability = mean(probabilities),
    model_probability_min = min(probabilities),
    model_probability_max = max(probabilities),
    model_probability_sd = stats::sd(probabilities),
    number_of_models = length(probabilities),
    warnings = observed_range_warnings(values, ranges)
  )
}

predict_clbr18 <- function(age, amh, infertility_duration, waist_baseline, fat_loss_percent, root = calculator_root()) {
  prediction <- predict_live_birth_probability(age, amh, infertility_duration, waist_baseline, fat_loss_percent, root)
  list(
    predicted_probability = prediction$final_probability,
    predicted_percentage = sprintf("%.1f%%", 100 * prediction$final_probability),
    model = "M2_FINAL",
    outcome = "18-month cumulative live birth probability",
    model_variation = list(
      min = prediction$model_probability_min,
      max = prediction$model_probability_max,
      sd = prediction$model_probability_sd
    ),
    warning = unname(prediction$warnings)
  )
}

# Internal audit only: uses each original patient's corresponding completed-data row
# with its matching frozen model. This is required to reproduce Step 5B exactly.
reproduce_m2_original_cohort <- function(root = calculator_root()) {
  engine <- load_m2_calculator_engine(root)
  completed_path <- file.path(root, "outputs", "imputation_v2", "completed_datasets_v2.rds")
  reference_path <- file.path(root, "outputs", "modeling", "step4b", "step4b_prediction_stability.csv")
  completed <- readRDS(completed_path)
  reference <- read.csv(reference_path, check.names = FALSE)
  reference <- reference[reference$model == "M2_ADIPOSITY", , drop = FALSE]
  reference <- reference[order(reference$original_row_id), , drop = FALSE]
  if (length(completed) != 20L || any(vapply(completed, nrow, integer(1)) != 268L) || nrow(reference) != 268L) stop("Required frozen reproduction inputs are invalid.")
  reproduced <- vapply(seq_len(268L), function(row) {
    probs <- vapply(seq_along(engine$models), function(i) {
      x <- matrix(as.numeric(completed[[i]][row, engine$predictor_order]), nrow = 1L, dimnames = list(NULL, engine$predictor_order))
      as.numeric(stats::predict(engine$models[[i]], newx = x, type = "response"))
    }, numeric(1))
    mean(probs)
  }, numeric(1))
  difference <- reproduced - reference$original_full_data_prediction
  list(
    patient_results = data.frame(
      original_row_id = reference$original_row_id,
      frozen_step5b_prediction = reference$original_full_data_prediction,
      calculator_reproduced_prediction = reproduced,
      absolute_difference = abs(difference)
    ),
    summary = data.frame(
      maximum_absolute_difference = max(abs(difference)),
      mean_absolute_difference = mean(abs(difference)),
      correlation = stats::cor(reproduced, reference$original_full_data_prediction)
    )
  )
}

write_calculator_artifacts <- function(root = calculator_root()) {
  output_dir <- file.path(root, "outputs", "calculator_engine")
  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  engine <- load_m2_calculator_engine(root)
  ranges <- read.csv(calculator_ranges_path(root), check.names = FALSE)
  calculator_ranges <- data.frame(
    Predictor = c("age", "amh", "infertility_duration", "waist_baseline", "fat_loss_percent"),
    Minimum = ranges$min[match(c("age", "amh", "infertility_duration", "waist_baseline", "bodyfat_loss_pp"), ranges$predictor)],
    Maximum = ranges$max[match(c("age", "amh", "infertility_duration", "waist_baseline", "bodyfat_loss_pp"), ranges$predictor)],
    Median = ranges$median[match(c("age", "amh", "infertility_duration", "waist_baseline", "bodyfat_loss_pp"), ranges$predictor)],
    P2.5 = ranges$P2_5[match(c("age", "amh", "infertility_duration", "waist_baseline", "bodyfat_loss_pp"), ranges$predictor)],
    P97.5 = ranges$P97_5[match(c("age", "amh", "infertility_duration", "waist_baseline", "bodyfat_loss_pp"), ranges$predictor)]
  )
  write.csv(calculator_ranges, file.path(output_dir, "calculator_training_ranges.csv"), row.names = FALSE)
  reproduction <- reproduce_m2_original_cohort(root)
  if (reproduction$summary$maximum_absolute_difference >= 1e-10) stop("Calculator reproduction test failed; deployment artifacts were not accepted.")
  write.csv(reproduction$summary, file.path(output_dir, "calculator_reproduction_test.csv"), row.names = FALSE)
  metadata <- c(
    "{",
    '  "model": "M2_FINAL",',
    '  "outcome": "18-month cumulative live birth probability",',
    '  "deployment": "Predictive averaging across 20 MICE-derived Ridge logistic regression models",',
    '  "number_of_models": 20,',
    '  "predictors": ["age", "amh", "infertility_duration", "waist_baseline", "fat_loss_percent"],',
    '  "fat_loss_mapping": "fat_loss_percent maps exactly to bodyfat_loss_pp and is measured in percentage points",',
    '  "lambda_rule": "lambda.min",',
    '  "frozen_engine_path": "outputs/modeling/step5b/m2_final_predictive_averaging_engine.rds"',
    "}"
  )
  writeLines(metadata, file.path(output_dir, "calculator_model_metadata.json"))
  file.copy(file.path(root, "scripts", "predict_m2_calculator.R"), file.path(output_dir, "predict_m2_calculator.R"), overwrite = TRUE)
  writeLines(c(
    "# M2_FINAL calculator engine", "",
    "This directory contains a deployment layer for the frozen M2_FINAL model.",
    "No MICE rerun, bootstrap rerun, model refit, variable selection, or recalibration was performed.", "",
    "- `predict_m2_calculator.R`: frozen-engine deployment function copy.",
    "- `calculator_training_ranges.csv`: observed development-cohort ranges.",
    "- `calculator_reproduction_test.csv`: exact original-cohort reproduction audit.",
    "- `calculator_test_results.csv`: three functional test cases.",
    "- `calculator_model_metadata.json`: API-facing model metadata.",
    "- `calculator_engine_validation_report.md`: final validation status."
  ), file.path(output_dir, "README.md"))
  invisible(list(engine = engine, reproduction = reproduction))
}
