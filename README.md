# ShotVision
Track basketball shot statistics live. Built with Swift and Python.

## Layout

- `docs/`: planning docs (kept private, not in this repository)
- `data/`: footage and labels (local only, git-ignored)
- `config/`: thresholds shared by Python and the app
- `prototype/`: Python pipeline and evaluation
- `ios/`: Xcode project (`ShotTracker`)
- `tools/`: Mac helper scripts

## Python

```bash
source .venv/bin/activate
cd prototype
python -m pytest -q
python calibrate.py clip.mov high_school ../data/labels/clip.calibration.json
python label_clip.py clip.mov ../data/labels/clip.truth.csv
swift ../tools/extract_poses.swift clip.mov ../data/output/clip.poses.json
python run_pipeline.py clip.mov ../data/labels/clip.calibration.json --poses ../data/output/clip.poses.json
python evaluate.py ../data/labels/clip.truth.csv ../data/output/clip/shots.csv
# Model detector: pip install -r requirements-model.txt, then add
#   --weights ../models/yolo11n.pt to run_pipeline.py
```

Run `python make_fixtures.py` after changing shot logic or `config/pipeline.json`;
the Swift tests compare against its output.

## YouTube search (optional)

Without a key the Videos screen shows the list in `ios/ShotTracker/Videos/videos.json`.
For live search, make a key in the Google Cloud console, restrict it to the YouTube Data
API v3, and save it as `ios/ShotTracker/Videos/youtube.key` (git-ignored). Anyone with the
built app can extract the key, so do not ship it publicly.

## Coach voice

`python tools/fetch_voice.py` downloads the Kokoro voice (91 MB, git-ignored) into `ios/KokoroVoice`.
Without it the coach uses Apple's voice.

## iOS

Open `ios/ShotTracker.xcodeproj`, pick your team under Signing, choose the iPhone, Run.
`ios/make_project.py` regenerates the project file (this discards signing settings made in Xcode).

The app uses `ios/ShotTracker/BallDetector.mlpackage` if present (git-ignored, so a fresh
clone needs it), otherwise a colour-and-motion baseline. Neither has measured accuracy.
To rebuild it, in an environment with `numpy<2.4 torch==2.7.0 torchvision==0.22.0
ultralytics==8.4.244 coremltools==9.0`:
`yolo export model=models/yolo11n.pt format=coreml nms=True imgsz=640`, then copy the
`.mlpackage` to `ios/ShotTracker/BallDetector.mlpackage`.
