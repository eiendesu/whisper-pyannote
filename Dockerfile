# =============================================================================
# RunPod Serverless - Git-Based Code Deployment Dockerfile
# =============================================================================
# BENEFICI:
# ✅ Update istantanei: modifica handler.py su GitHub → RunPod usa la nuova versione
# ✅ Zero rebuild: mai più 31GB da ricompilare per modifiche al codice
# ✅ Version control: rollback facile a versioni precedenti
# ✅ Team collaboration: tutti vedono le modifiche in tempo reale
# =============================================================================

FROM runpod/pytorch:2.1.0-py3.10-cuda11.8.0-devel-ubuntu22.04

# Set working directory
WORKDIR /app

# =============================================================================
# LAYER 1: System Dependencies (CACHED - rebuilt solo se cambiano)
# =============================================================================
RUN apt-get update && apt-get install -y \
    ffmpeg \
    git \
    curl \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# =============================================================================
# LAYER 2: Python Dependencies (CACHED - rebuilt solo se cambiano le versioni)
# =============================================================================

# Aggiorna pip per evitare warning
RUN pip install --upgrade pip

# RunPod SDK
RUN pip install --no-cache-dir runpod

# PyTorch ecosystem con versioni allineate per CUDA 11.8
RUN pip install --no-cache-dir \
    torch==2.1.0+cu118 \
    torchvision==0.16.0+cu118 \
    torchaudio==2.1.0+cu118 \
    --index-url https://download.pytorch.org/whl/cu118

# Audio processing libraries
RUN pip install --no-cache-dir \
    ffmpeg-python \
    librosa \
    soundfile

# ML/AI libraries
RUN pip install --no-cache-dir \
    openai-whisper \
    pyannote.audio

# =============================================================================
# LAYER 3: Startup Script (FAST - rebuild solo se cambi questo)
# =============================================================================

# Crea script di startup che scarica il codice da GitHub
RUN cat > start.sh << 'EOF'
#!/bin/bash

echo "🚀 Starting RunPod Whisper + Pyannote Service..."
echo "📡 Repository: https://github.com/eiendesu/whisper-pyannote"

# Funzione per gestire errori
handle_error() {
    echo "❌ Error: \$1"
    exit 1
}

# Pulisci eventuali file precedenti
echo "🧹 Cleaning up previous files..."
rm -rf /tmp/whisper-repo handler.py 2>/dev/null || true

# Clone del repository con retry logic
echo "📥 Cloning latest code from GitHub..."
for attempt in 1 2 3; do
    if git clone https://github.com/eiendesu/whisper-pyannote.git /tmp/whisper-repo; then
        echo "✅ Successfully cloned repository (attempt $attempt)"
        break
    else
        echo "⚠️  Clone attempt $attempt failed, retrying..."
        sleep 2
        if [ $attempt -eq 3 ]; then
            handle_error "Failed to clone repository after 3 attempts. Check GitHub connectivity."
        fi
    fi
done

# Verifica che handler.py esista nel repo
if [ ! -f "/tmp/whisper-repo/handler.py" ]; then
    handle_error "handler.py not found in repository. Please ensure the file exists in the root of your GitHub repo."
fi

# Copia il file handler
echo "📄 Copying handler.py..."
cp /tmp/whisper-repo/handler.py . || handle_error "Failed to copy handler.py"

# Verifica che il file sia stato copiato
if [ ! -f "handler.py" ]; then
    handle_error "handler.py was not copied successfully"
fi

echo "✅ Code successfully loaded from GitHub"
echo "🎯 Starting Whisper + Pyannote handler..."
echo "================================================"

# Avvia il handler
exec python -u handler.py
EOF

# Rendi lo script eseguibile
RUN chmod +x start.sh

# =============================================================================
# LAYER 4: Runtime Configuration
# =============================================================================

# Esponi informazioni per debugging
LABEL maintainer="eiendesu"
LABEL description="RunPod Serverless - Whisper + Pyannote with Git-based deployment"
LABEL repository="https://github.com/eiendesu/whisper-pyannote"

# Comando di avvio - usa lo script che scarica il codice fresh da GitHub
CMD ["./start.sh"]

# =============================================================================
# ARCHITETTURA FINALE:
# 
# 🏗️  BUILD TIME (una volta):
#     Layer 1: Sistema base + ffmpeg/git
#     Layer 2: PyTorch, Whisper, Pyannote (31GB di dipendenze)
#     Layer 3: Script startup (1KB)
#
# ⚡ RUNTIME (ogni avvio):
#     1. Clone fresh da GitHub (5-10 secondi)
#     2. Copy handler.py (istantaneo)  
#     3. Start handler con codice aggiornato
#
# 🔄 UPDATE PROCESS:
#     1. Modifica handler.py su GitHub
#     2. Push le modifiche
#     3. RunPod rileva nuovo job → cold start → scarica codice nuovo
#     4. ZERO rebuild dell'immagine Docker!
# =============================================================================