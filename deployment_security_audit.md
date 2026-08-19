# Deployment security and data audit

## Scope

Audit target: `deployment/` only. This is the intended public release context.

## Included runtime files

- `app.py`: standard-library Python web service.
- `frontend/`: static calculator HTML, CSS, and JavaScript.
- `scripts/predict_m2_calculator.R` and `scripts/predict_m2_api_bridge.R`: read-only inference functions.
- `outputs/modeling/step5b/m2_final_predictive_averaging_engine.rds`: frozen 20-model prediction engine.
- `outputs/modeling/step5b/step5b_predictor_training_ranges.csv`: aggregate predictor ranges only.

## Excluded from release package

- Original Excel source data.
- Any raw patient-level CSV/RDS table.
- Patient identifiers, outpatient/hospital identifiers, names, or dates.
- MICE completed datasets and MICE objects.
- Bootstrap results and prediction-stability patient-level tables.
- Credentials, tokens, cookies, browser data, and environment files.

## Logging and persistence

`app.py` writes only operational HTTP request status to standard error. It does not log request bodies, input values, prediction values, or create a database/history store.

## Result

**PASS** — The audited release file allowlist contains no identifiable clinical source data or credentials. This result applies to the current `deployment/` folder and must be repeated after any file is added.

## Frozen-engine integrity

The SHA-256 checksum of the source frozen engine and the deployment copy was identical at packaging time:

`AF3D80C0111546A04759A572AD3C867D1C64544BDF58577F0F15DF4BCBFBDCB2`
