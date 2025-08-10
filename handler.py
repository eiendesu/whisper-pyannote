
import os
import torch
import whisper
import runpod
from pyannote.audio import Pipeline
import urllib.request
import time

# --- Model and Pipeline Setup ---
print("Loading models...")
WHISPER_MODEL = whisper.load_model("large-v2", download_root="/app/models")

# Get HF_TOKEN from environment variables and validate it exists
HF_TOKEN = os.environ.get("HF_TOKEN")
if not HF_TOKEN:
    raise ValueError("HF_TOKEN environment variable is required!")

# Load pyannote speaker diarization pipeline
DIARIZATION_PIPELINE = Pipeline.from_pretrained(
    "pyannote/speaker-diarization-3.1",
    use_auth_token=HF_TOKEN,
    cache_dir="/app/models"
)

# Move diarization pipeline to CUDA
DIARIZATION_PIPELINE.to(torch.device("cuda"))
print("Models loaded successfully.")


def handler(job):
    """
    Handler function that gets executed for each API request.
    
    Args:
        job (dict): Job data containing input parameters
        
    Returns:
        dict: Results containing transcription and speaker diarization data
    """
    job_input = job.get('input', {})
    
    # Extract audio URL from input
    audio_url = job_input.get('audio_url')
    if not audio_url:
        return {"error": "The 'audio_url' parameter is required."}
    
    # Download audio file to temporary path
    temp_audio_path = "temp_audio.wav"
    try:
        print(f"Downloading audio from: {audio_url}")
        urllib.request.urlretrieve(audio_url, temp_audio_path)
    except Exception as e:
        return {"error": f"Error downloading audio file: {str(e)}"}
    
    # --- Start Processing ---
    start_time = time.time()
    
    try:
        # 1. Transcription with Whisper
        print("Starting Whisper transcription...")
        transcribe_result = WHISPER_MODEL.transcribe(
            temp_audio_path, 
            language="it", 
            fp16=torch.cuda.is_available()
        )
        print("Whisper transcription completed.")
        
        # 2. Speaker Recognition with pyannote
        print("Starting speaker diarization with pyannote...")
        diarization_result = DIARIZATION_PIPELINE(temp_audio_path)
        print("Speaker diarization completed.")
        
        end_time = time.time()
        
        # Create speaker timeline by correctly iterating over diarization results
        # Fix: Properly unpack segment, track, label from itertracks(yield_label=True)
        speaker_timeline = []
        for segment, track, label in diarization_result.itertracks(yield_label=True):
            speaker_info = {
                "speaker": label,
                "start": round(segment.start, 2),
                "end": round(segment.end, 2)
            }
            speaker_timeline.append(speaker_info)
        
        # Prepare final result
        output = {
            "transcription_text": transcribe_result["text"],
            "segments": transcribe_result["segments"],
            "speaker_timeline": speaker_timeline,
            "processing_time_seconds": round(end_time - start_time, 2)
        }
        
        return output
        
    except Exception as e:
        return {
            "error": f"Error during processing: {str(e)}",
            "error_type": str(type(e).__name__)
        }
    
    finally:
        # Clean up temporary files
        try:
            if os.path.exists(temp_audio_path):
                os.remove(temp_audio_path)
                print("Temporary audio file cleaned up.")
        except Exception as cleanup_error:
            print(f"Warning: Could not clean up temporary file: {cleanup_error}")


# Start the RunPod serverless worker
if __name__ == "__main__":
    runpod.serverless.start({"handler": handler})

