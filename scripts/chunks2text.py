#!/usr/bin/env python3
"""Convert audio chunks to text using speech recognition."""

import time
import datetime
import urllib
from pydub import AudioSegment, silence
import speech_recognition as sr
from pathlib import PurePath
import os
import argparse
import json
import logging
from urllib.error import HTTPError
import requests

logging.basicConfig(level=logging.INFO)
log = logging.getLogger("chunks2text")

# Mistral API configuration
MISTRAL_API_URL = "https://api.mistral.ai/v1/audio/transcriptions"
MISTRAL_MODEL_DEFAULT = "voxtral-mini-2602"
MISTRAL_APIKEY = os.environ.get("MISTRAL_APIKEY")
WHISPER_MODEL_DEFAULT = "small"

if not MISTRAL_APIKEY:
    log.warning("MISTRAL_APIKEY environment variable not set. Mistral transcription will be disabled.")

# prepare silero

from silero import silero_stt, silero_tts
import torch

device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')  # fall back to CPU when torch has no CUDA build
model_sst, decoder, utils = silero_stt(language='de',version='v4',device=device,jit_model="jit_large")
(read_batch, _ , _, prepare_model_input) = utils  # see function signature for details
# model_tts , _ = silero_tts( language='de',  speaker='v3_de',device=device)

def audioToText(wavfile):
    input = prepare_model_input(read_batch([wavfile]),device=device)
    output = model_sst(input)

    text =""
    for example in output:
        text = text + decoder(example.cpu())
    return text

import whisper

# Set from CLI args in main(); module-level default keeps standalone use working.
whisper_model_name = WHISPER_MODEL_DEFAULT
_whisper_model = None

def _get_whisper():
    global _whisper_model
    if _whisper_model is None:
        _whisper_model = whisper.load_model(whisper_model_name)
        dev = str(next(_whisper_model.parameters()).device)
        print(f"whisper ({whisper_model_name}) running on {'GPU' if dev.startswith('cuda') else 'CPU'} ({dev})")
    return _whisper_model

def whisperToText(wavfile):
    return _get_whisper().transcribe(wavfile,language="de",fp16=False)["text"]


def mistralToText(wavfile, model=MISTRAL_MODEL_DEFAULT, api_url=MISTRAL_API_URL):
    """Transcribe audio using Mistral AI API."""
    if not MISTRAL_APIKEY:
        raise RuntimeError("MISTRAL_APIKEY environment variable not set")
    
    headers = {
        "Authorization": f"Bearer {MISTRAL_APIKEY}"
    }
    
    with open(wavfile, 'rb') as audio_file:
        files = {
            'file': (os.path.basename(wavfile), audio_file, 'audio/wav')
        }
        data = {
            'model': model,
            'language': 'de'
        }
        
        response = requests.post(
            api_url,
            headers=headers,
            files=files,
            data=data,
            timeout=120
        )
        
        if response.status_code != 200:
            raise RuntimeError(f"Mistral API error {response.status_code}: {response.text}")
        
        result = response.json()
        return result.get('text', '')


def audiocppToText(wavfile, api_url, model, language="de"):
    """Transcribe audio via an OpenAI-compatible audio.cpp server."""
    with open(wavfile, 'rb') as audio_file:
        files = {'file': (os.path.basename(wavfile), audio_file, 'audio/wav')}
        data = {'model': model, 'language': language}
        response = requests.post(api_url, files=files, data=data, timeout=600)
    if response.status_code != 200:
        raise RuntimeError(f"audio.cpp API error {response.status_code}: {response.text}")
    return response.json().get('text', '')


def guess_sendungsnummer():
    log.info("Retrieving current bgt show number")
    url = "https://pad.binaergewitter.de/"
    ret = urllib.request.urlopen(url)
    return ret.geturl().split("/")[-1]

def humanize_time(secs):
    mins, secs = divmod(secs, 60)
    hours, mins = divmod(mins, 60)
    return '%02d:%02d:%02d' % (hours, mins, secs)


def load_metadata(metadata_path):
    """Load existing metadata file if it exists."""
    if os.path.exists(metadata_path):
        try:
            with open(metadata_path, 'r') as f:
                return json.load(f)
        except (json.JSONDecodeError, IOError) as e:
            log.warning(f"Could not load metadata file: {e}")
    return None


def save_metadata(metadata_path, metadata):
    """Save metadata file."""
    with open(metadata_path, 'w') as f:
        json.dump(metadata, f, indent=2)


def is_chunk_processed(metadata, chunk_name):
    """Check if a chunk was successfully processed."""
    if metadata is None:
        return False
    chunks = metadata.get('chunks', {})
    chunk_data = chunks.get(chunk_name, {})
    return chunk_data.get('status') == 'success'


def has_engine_result(metadata, chunk_name, engine_key):
    """Check if a specific engine result exists for a chunk."""
    if metadata is None:
        return False
    chunks = metadata.get('chunks', {})
    chunk_data = chunks.get(chunk_name, {})
    text_data = chunk_data.get('text', {})
    return engine_key in text_data


def main():
    parser = argparse.ArgumentParser(description='Convert audio chunks to text using speech recognition.')
    parser.add_argument('chunkdir', nargs='?', default=None,
                        help='Directory containing audio chunks (default: auto-detect from BGT)')
    parser.add_argument('metadata', nargs='?', default=None,
                        help='Path to metadata JSON file (default: <CHUNKDIR>.json)')
    parser.add_argument('--force', action='store_true',
                        help='Force re-doing TTS for all chunks, ignoring previous results')
    parser.add_argument('--mistral-model', default=MISTRAL_MODEL_DEFAULT,
                        help=f'Mistral model to use for transcription (default: {MISTRAL_MODEL_DEFAULT})')
    parser.add_argument('--mistral-api-url', default=MISTRAL_API_URL,
                        help=f'Mistral transcription API endpoint (default: {MISTRAL_API_URL})')
    parser.add_argument('--whisper-model', default=WHISPER_MODEL_DEFAULT,
                        help=f'Whisper model to use for transcription (default: {WHISPER_MODEL_DEFAULT})')
    parser.add_argument('--engines', default='whisper,mistral',
                        help='Comma-separated list of engines to run (default: whisper,mistral)')
    parser.add_argument('--audiocpp-api-url', default='',
                        help='audio.cpp server base url, e.g. https://audio.euer.syntax-fehler.de (empty = disable audiocpp engines)')
    parser.add_argument('--audiocpp-models', default='',
                        help='comma-separated audio.cpp model ids for engines audiocpp-<id> (e.g. parakeet,qwen3-asr)')
    args = parser.parse_args()
    engines = [e.strip() for e in args.engines.split(',') if e.strip()]
    mistral_api_url = args.mistral_api_url
    whisper_model_name = args.whisper_model

    folder_name = args.chunkdir or f"{guess_sendungsnummer()}_chunks"
    metadata_path = args.metadata or f"{folder_name}.json"
    force = args.force
    mistral_key= f'mistral-{args.mistral_model}'
    whisper_key = f'whisper-{whisper_model_name}'
    audiocpp_models = [m.strip() for m in args.audiocpp_models.split(',') if m.strip()]
    audiocpp_engine_cfg = {}  # engine name -> model_id
    audiocpp_keys = {}        # engine name -> metadata key
    for m in audiocpp_models:
        if args.audiocpp_api_url:
            audiocpp_engine_cfg[f'audiocpp-{m}'] = m
            audiocpp_keys[f'audiocpp-{m}'] = f'audiocpp-{m}'
    engine_keys = {"whisper": whisper_key, "mistral": mistral_key, **audiocpp_keys}
    r = sr.Recognizer()

    # Load existing metadata (unless force is set, which clears all previous results)
    metadata = load_metadata(metadata_path)
    if force:
        log.info("Force flag set, clearing all previous results and re-processing all chunks")
        metadata = None

    # Initialize or update metadata structure
    if metadata is None:
        metadata = {
            'status': 'in_progress',
            'run_start': datetime.datetime.now().isoformat(),
            'run_end': None,
            'total_duration_seconds': None,
            'chunks': {},
            'timing': {
                'engines': {}
            }
        }
    else:
        # Update for new run
        metadata['status'] = 'in_progress'
        metadata['run_start'] = datetime.datetime.now().isoformat()
        metadata['run_end'] = None

    start = time.time()
    files = sorted([f for f in os.listdir(folder_name) if f.endswith('.wav')])
    log.info(f"Start tts at {start} with dir {folder_name} ({len(files)} files)")

    # Track engine timing across all chunks
    engine_totals = metadata.get('timing', {}).get('engines', {})
    for k in engine_keys.values():
        engine_totals.setdefault(k, {'total_seconds': 0, 'chunks_processed': 0})

    total_length = 0
    processed_count = 0
    skipped_count = 0

    for f in files:
        file_path = PurePath(os.path.join(folder_name, f))
        segment = AudioSegment.from_file(file_path, file_path.suffix[1:])
        first_speech = round(silence.detect_leading_silence(segment, -40, 10) / 1000, 2)
        length = round(len(segment) / 1000, 2)

        # Determine what needs to be processed per engine
        chunk_exists = f in metadata.get('chunks', {})
        needs = {}
        for eng, key in engine_keys.items():
            if eng not in engines:
                continue
            if eng == "mistral" and not MISTRAL_APIKEY:
                continue
            if eng.startswith("audiocpp-") and not args.audiocpp_api_url:
                continue
            needs[eng] = force or not has_engine_result(metadata, f, key)

        # Skip chunk entirely if all engines already have results
        if not needs:
            log.info(f"Skipping chunk {f}: all engines already have results")
            chunk_data = metadata['chunks'].get(f, {})
            total_length += chunk_data.get('length', length)
            skipped_count += 1
            continue

        chunk_start = time.time()
        
        # Preserve existing chunk data when adding new engine results
        if chunk_exists and not force:
            chunk_data = metadata['chunks'][f].copy()
            chunk_data['updated_at'] = datetime.datetime.now().isoformat()
            # Ensure text and timing dicts exist
            if 'text' not in chunk_data:
                chunk_data['text'] = {}
            if 'timing' not in chunk_data:
                chunk_data['timing'] = {}
        else:
            chunk_data = {
                "status": "in_progress",
                "text": {},
                "length": length,
                "begin": total_length,
                "begin_speech": total_length + first_speech,
                "human_time": str(datetime.timedelta(seconds=(total_length + first_speech))),
                "speech_offset": first_speech,
                "timing": {},
                "processed_at": datetime.datetime.now().isoformat()
            }

        total_length += length

        with sr.AudioFile(str(file_path)) as source:
            for eng in needs:
                key = engine_keys[eng]
                t0 = time.time()
                log.info(f"Handling file {file_path} with {eng}")
                try:
                    if eng == "whisper":
                        text = whisperToText(str(file_path))
                    elif eng == "mistral":
                        text = mistralToText(str(file_path), model=args.mistral_model, api_url=args.mistral_api_url)
                    else:
                        model_id = audiocpp_engine_cfg[eng]
                        text = audiocppToText(str(file_path), args.audiocpp_api_url, model_id)
                    chunk_data['text'][key] = text
                    dur = round(time.time() - t0, 2)
                    chunk_data['timing'][key] = dur
                    engine_totals[key]['total_seconds'] += dur
                    engine_totals[key]['chunks_processed'] += 1
                    logging.info(f"{eng}: {chunk_data['text'][key]}")
                    logging.info(f"{eng} took {round(dur)} seconds")
                    if chunk_data['status'] != 'error':
                        chunk_data['status'] = 'success'
                except Exception as e:
                    log.error(f"Error processing {f} with {eng}: {e}")
                    chunk_data['status'] = 'error'
                    chunk_data['error'] = str(e)

        chunk_end = time.time()
        chunk_data['total_chunk_time_seconds'] = round(chunk_end - chunk_start, 2)

        # Save chunk to metadata
        metadata['chunks'][f] = chunk_data
        metadata['timing']['engines'] = engine_totals

        # Save metadata after each successful chunk
        save_metadata(metadata_path, metadata)
        processed_count += 1
        log.info(f"Saved metadata after processing {f}")

    end = time.time()
    time_needed = end - start

    # Finalize metadata
    metadata['status'] = 'success'
    metadata['run_end'] = datetime.datetime.now().isoformat()
    metadata['total_duration_seconds'] = round(time_needed, 2)
    metadata['total_audio_length_seconds'] = round(total_length, 2)
    metadata['chunks_processed'] = processed_count
    metadata['chunks_skipped'] = skipped_count
    metadata['timing']['engines'] = engine_totals

    save_metadata(metadata_path, metadata)

    log.info(f"Finished tts at {end}, took {time_needed/60:.2f} Minutes")
    log.info(f"Processed: {processed_count}, Skipped: {skipped_count}")

    # Output the chunks data (compatible with previous output)
    output = {k: v for k, v in metadata['chunks'].items()}
    print(json.dumps(output))


if __name__ == "__main__":
    main()
