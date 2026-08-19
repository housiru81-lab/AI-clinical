# Pre-deployment audit — M2 calculator v1.0.0

Date: 2026-08-19

## Release scope

The proposed release is the `deployment/` directory only. It contains the production Python web service, static frontend, read-only R prediction bridge and calculator functions, frozen prediction engine, aggregate training-range summary, Docker/Render configuration, and release documentation.

## Sensitive-data and secret review

- No raw clinical dataset, source Excel workbook, completed MICE dataset, MICE object, bootstrap table, or patient-level prediction table is present in the deployment directory.
- No patient identifiers, names, outpatient or hospital identifiers, contact details, credentials, API keys, tokens, cookies, or environment files are present.
- The only `.rds` file is `outputs/modeling/step5b/m2_final_predictive_averaging_engine.rds`, the frozen deployment engine. Its SHA-256 is `AF3D80C0111546A04759A572AD3C867D1C64544BDF58577F0F15DF4BCBFBDCB2`.
- The only CSV runtime input is `step5b_predictor_training_ranges.csv`, an aggregate predictor-range summary.
- The R calculator source includes non-executed artifact-building helper functions that refer to analysis-only paths; those source artifacts are absent from this package, and the production bridge invokes only `predict_clbr18()`.

## Configuration review

- `app.py` serves the frontend, `/health`, and `/predict`, and binds to `0.0.0.0:$PORT`.
- `render.yaml` defines a Docker web service with `/health` as its health check.
- The Dockerfile contains no secrets and copies only the runtime allowlist.

## Result

**PASS** — the deployment package is suitable to publish as a deployment-only repository. The frozen model artifact and prediction logic were not modified.
