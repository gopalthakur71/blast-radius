FROM python:3.12-slim

RUN useradd --system webapp

WORKDIR /opt/webapp 

RUN mkdir /opt/webapp/data && chown webapp:webapp /opt/webapp/data

COPY requirements.txt .

RUN pip install --no-cache-dir  -r requirements.txt

ENV PORT=8000 APP_VERSION=0.1.0 DATA_DIR=/opt/webapp/data

COPY main.py .

USER webapp

CMD ["uvicorn","main:app","--host","0.0.0.0","--port","8000"]