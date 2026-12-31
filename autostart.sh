#!/bin/bash
# Wait 5 seconds for RunPod to initialize network ports
sleep 5

# --- 1. GLOBAL VARIABLES ---
# (Fill in your token before saving!)
export HF_TOKEN="${HF_TOKEN}"
export HF_HOME="/workspace/huggingface_cache"
export PYTORCH_CUDA_ALLOC_CONF="expandable_segments:True"
export TMPDIR="/workspace/tmp"
mkdir -p $TMPDIR

# --- 2. REPOSITORY CHECK (The Fresh Drive Fix) ---
REPO_URL="https://github.com/anothermartz/Personaplex-runpod.git"
APP_DIR="/workspace/Personaplex-runpod"
OLD_APP_DIR="/workspace/Personaplex-oneclicker"

if [ ! -d "$APP_DIR" ]; then
    echo "App not found on this drive. Cloning repository..."
    # Clone to a temporary name first, so an interrupted download is retried on the next boot
    rm -rf "$APP_DIR.partial"
    if ! git clone "$REPO_URL" "$APP_DIR.partial" || ! mv "$APP_DIR.partial" "$APP_DIR"; then
        echo "ERROR: Could not download $REPO_URL. Restart the pod to try again."
        exit 1
    fi
else
    echo "Repository found. Booting sequence initiated..."
fi

# Drives set up by the older version of this script still have its folder
if [ -d "$OLD_APP_DIR" ]; then
    echo "NOTE: $OLD_APP_DIR is no longer used. To free up space, delete it with: rm -rf $OLD_APP_DIR"
fi

cd "$APP_DIR" || exit 1

# Set the Python path now that we are in the right folder
export PYTHONPATH="$APP_DIR/moshi"

# --- 3. HARDWARE ARCHITECTURE CHECK ---
CURRENT_ARCH=$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader | head -n 1 | tr -d ' ')

if [[ "$CURRENT_ARCH" == 12.* ]]; then
    # BLACKWELL MODE
    ENV_DIR="venv_blackwell"
    echo "Routing to $ENV_DIR (Blackwell Architecture)..."
    if [ ! -d "$ENV_DIR" ]; then
        echo "Building clean-room Blackwell environment..."
        python3 -m venv $ENV_DIR
        source $ENV_DIR/bin/activate
        
        # 1. Install EVERYTHING from the master list (which secretly installs the wrong PyTorch)
        pip install -r ./moshi/requirements.txt

        # 2. Cleanly rip out the incompatible PyTorch that the requirements file just installed
        pip uninstall -y torch torchvision torchaudio

        # 3. THE BLACKWELL OVERRIDE: Install the pure nightly drivers
        pip install --pre torch torchvision torchaudio --index-url https://download.pytorch.org/whl/nightly/cu128 --no-cache-dir

        # 4. Install the UI and the Hugging Face bridges
        pip install ./moshi/. accelerate huggingface_hub
    else
        source $ENV_DIR/bin/activate
    fi
else
    # STANDARD MODE (Ada/Ampere)
    ENV_DIR="venv_standard"
    echo "Routing to $ENV_DIR (Standard Architecture)..."
    if [ ! -d "$ENV_DIR" ]; then
        echo "Building bridged Standard environment..."
        python3 -m venv $ENV_DIR --system-site-packages
        source $ENV_DIR/bin/activate
        
        # Install dependencies and UI
        pip install -r ./moshi/requirements.txt
        pip install ./moshi/. accelerate huggingface_hub
    else
        source $ENV_DIR/bin/activate
    fi
fi

# --- 4. VOICE MODEL CHECK ---
if [ ! -d "$APP_DIR/voices" ]; then
    echo "Voice models missing. Downloading 16GB Moshi model (this will take a few minutes)..."
    python -c "import os; from huggingface_hub import hf_hub_download; import tarfile; from pathlib import Path; voices_tgz = hf_hub_download('nvidia/personaplex-7b-v1', 'voices.tgz', token=os.environ.get('HF_TOKEN')); voices_tgz = Path(voices_tgz); voices_dir = Path.cwd() / 'voices'; voices_dir.mkdir(exist_ok=True); tarfile.open(voices_tgz, 'r:gz').extractall(path=voices_dir); print('Voices extracted successfully.')"
fi

# --- 5. LAUNCH THE SERVER ---
echo "All checks passed. Launching PersonaPlex..."
python -m moshi.server --host 0.0.0.0 --port 8998 --static none --voice-prompt-dir voices
