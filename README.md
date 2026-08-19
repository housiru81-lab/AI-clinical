# M2_FINAL calculator v1.0.0 deployment package

## Release status

Version: **1.0.0**. Public URL: **pending deployment validation**.

This deployment-only folder contains no raw clinical Excel data, patient-level completed datasets, bootstrap results, or identifiable source records. It contains only the frozen deployment RDS, its non-identifying training-range summary, the read-only R calculator layer, the R bridge, static frontend assets, and the production Python server.

## Architecture

```text
Browser → Python web service → R bridge → frozen M2 RDS → 20 glmnet predictions → arithmetic predictive average
```

The same Python service serves `GET /`, `POST /predict`, and `GET /health`. The frontend calls the relative endpoint `/predict`; production has no localhost dependency and no CORS requirement.

## Runtime requirements

- R 4.3.1.
- R package `glmnet` (the frozen RDS contains `glmnet` model objects). Its installed runtime dependency chain includes `Matrix`, `foreach`, `iterators`, and `shape`.
- Python 3 standard library only; no third-party Python package is required.

## Run locally without Docker

```powershell
Set-Location "<project-root>\deployment"
$env:R_SCRIPT = "<path-to-Rscript.exe>"
$env:PORT = "8010"
python .\app.py
```

Open `http://127.0.0.1:8010/`.

## Build and run with Docker

```powershell
Set-Location "<project-root>\deployment"
docker build -t m2-livebirth-calculator:1.0.0 .
docker run --rm -p 8000:8000 -e PORT=8000 m2-livebirth-calculator:1.0.0
```

Test the health endpoint:

```powershell
Invoke-RestMethod http://127.0.0.1:8000/health
```

Reference prediction test:

```powershell
$body = @{ age = 32.5; amh = 3.8; infertility_duration = 4; waist_baseline = 93.2; fat_loss_percent = 6 } | ConvertTo-Json
Invoke-RestMethod -Uri http://127.0.0.1:8000/predict -Method POST -ContentType "application/json" -Body $body
```

The expected raw probability is `0.5224551133649004`; required absolute difference is `< 1e-6`.

## Render deployment

The folder includes `render.yaml` and `Dockerfile`. Publish this deployment-only repository (not the complete research workspace) to a private Git repository, then create a Render Docker Web Service from it. Configure `/health` as the health-check path. Render supplies `PORT`; `app.py` binds to `0.0.0.0:$PORT`.

After any redeploy, test the public HTTPS URL for `/`, `/health`, and `/predict` using the reference case before representing the release as ready.

## Limitations

The model is internally validated only; external validation is pending. It is intended for research and clinical counseling support and does not estimate the causal effect of fat loss on live birth.
