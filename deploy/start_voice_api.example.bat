@echo off
cd /d C:\voice-api
for /f "delims=" %%I in ('.venv\Scripts\python.exe -c "import certifi; print(certifi.where())"') do set "SSL_CERT_FILE=%%I"
.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8001
