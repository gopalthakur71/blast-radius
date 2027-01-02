
# ---------- Stage 1: install the packages ----------
FROM python:3.12-slim AS build
WORKDIR /build
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ---------- Stage 2: run the app ----------

FROM python:3.12-slim

RUN useradd --system webapp

WORKDIR /opt/webapp 

RUN mkdir /opt/webapp/data && chown webapp:webapp /opt/webapp/data

#Bring the installed packages over from stage 1
COPY --from=build /install /usr/local

ENV PORT=8000 APP_VERSION=0.1.0 DATA_DIR=/opt/webapp/data

COPY main.py .

USER webapp

CMD ["uvicorn","main:app","--host","0.0.0.0","--port","8000"]

