# Read-only command-line bridge for the local JSON API.
# It calls the validated calculator function and does not alter any model object.

args <- commandArgs(trailingOnly = TRUE)

if (length(args) != 5L) {
  stop("Expected five numeric inputs: age, amh, infertility_duration, waist_baseline, fat_loss_percent.")
}

values <- suppressWarnings(as.numeric(args))
if (any(!is.finite(values))) {
  stop("All prediction inputs must be finite numeric values.")
}

source("scripts/predict_m2_calculator.R")

p <- predict_clbr18(
  age = values[[1L]],
  amh = values[[2L]],
  infertility_duration = values[[3L]],
  waist_baseline = values[[4L]],
  fat_loss_percent = values[[5L]]
)

write_value <- function(name, value) {
  cat(name, "=", value, "\n", sep = "")
}

write_value("probability", sprintf("%.17g", p$predicted_probability))
write_value("percentage", p$predicted_percentage)
write_value("model", p$model)
write_value("outcome", p$outcome)
write_value("minimum", sprintf("%.17g", p$model_variation$min))
write_value("maximum", sprintf("%.17g", p$model_variation$max))
write_value("sd", sprintf("%.17g", p$model_variation$sd))
write_value("warning", paste(p$warning, collapse = intToUtf8(31L)))
