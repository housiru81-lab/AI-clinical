FROM rocker/r-ver:4.3.1

RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 r-cran-glmnet \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY app.py /app/app.py
COPY frontend /app/frontend
COPY scripts /app/scripts
COPY outputs/modeling/step5b/m2_final_predictive_averaging_engine.rds /app/outputs/modeling/step5b/m2_final_predictive_averaging_engine.rds
COPY outputs/modeling/step5b/step5b_predictor_training_ranges.csv /app/outputs/modeling/step5b/step5b_predictor_training_ranges.csv

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    R_LIBS_SITE=/usr/lib/R/site-library \
    R_SCRIPT=Rscript

EXPOSE 8000
CMD ["python3", "app.py"]
