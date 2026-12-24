# Wake-up photo model

`wake_object.tflite` turns a camera frame into a list of 1024 numbers (an
image embedding). The Fajr alarm compares the live camera with the three
reference photos by cosine similarity. Everything runs on the phone; no
photo or embedding leaves it.

- Model: MobileNetV3-small image embedder (float32), from the MediaPipe
  model collection:
  https://storage.googleapis.com/mediapipe-models/image_embedder/mobilenet_v3_small/float32/latest/mobilenet_v3_small.tflite
- Licence: Apache License 2.0 (stated in the file's own metadata).
- Size: 4,117,670 bytes. SHA-256:
  bbbb4c51a55a53905af1daec995ca1aae355046f8839bb8c9f5ce9271394bc40
- Input: 224 x 224 RGB, float32 in 0..1. Output: 1024 floats.

## Calibration

The strictness thresholds in `lib/data/companion/fajr_alarm.dart` were set
by running this model on CC0 and public-domain sample images that ship with
scikit-image (camera, astronaut, chelsea, coffee, rocket, clock, brick,
gravel, grass, text, cell, Hubble deep field, retina, horse). Each image got
three references (light on, light off, another angle) and five "live"
frames (torch, torch at another angle, dim, blurred, closer).

- Same object: lowest score 0.64, median 0.89.
- Different objects: median 0.05; highest 0.49, except two near-identical
  grey textures (grass and gravel) at 0.83.
- Flat or near-black frames score up to 0.52, so frames that are too dark
  or plain are not counted at all.

Easy 0.62, Normal 0.70, Strict 0.78. `test/fixtures/wake_embeddings.json`
holds the embeddings of eight of those images (int8, base64), so the tests
check the thresholds without running the model.

`assets/sounds/fajr_chime.wav` is a chime made for Rattil (three
synthesised bell tones); no third-party sound.
