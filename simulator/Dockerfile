FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY simulator.py .

# Usuário sem privilégios (compatível com Pod Security "restricted").
USER 10001:10001
EXPOSE 8000
ENTRYPOINT ["python", "/app/simulator.py"]
