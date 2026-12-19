# VoiceMate – Federated Learning-Based Personalized Voice Assistant (Android)

```
app/      Flutter (Dart) Android app  → builds the APK
server/   Python federated server (FedAvg) + monitoring dashboard
.github/  GitHub Actions workflow that builds the APK automatically
```

## Requirement coverage
| ID | Where |
|----|-------|
| FR-01 Voice input | `app/lib/screens/assistant_screen.dart` (speech_to_text; typing also supported) |
| FR-02 Intent recognition | `app/lib/intent_model.dart` – on-device model (hashed n-grams + softmax regression) |
| FR-03 Mobile actions | `app/lib/actions.dart` + `app/android_overlay/MainActivity.kt` (open app, call, SMS, web search, time, history) |
| FR-04 Correction | "No, fix it" bottom sheet in the Assistant screen |
| FR-05 Local storage | `app/lib/storage.dart` (SQLite via sqflite) |
| FR-06 Personalization | `AppController.personalize()` + correction memory in `app_state.dart` |
| FR-07 Federated training | `app/lib/federated.dart` (local training, uploads weights only) |
| FR-08 FedAvg | `server/app.py` `fedavg()` |
| FR-09 Global model update | `GET /api/model` → `applyGlobalWeights()` |
| FR-10 Monitoring | server dashboard `http://SERVER:8080/` and the "Federated" tab in the app |
| NFR-03/05 | only weights + counts are sent; API-key header; use HTTPS (reverse proxy) in production |

## 1. Build the APK
**Option A – GitHub (no local setup):** push this folder to a GitHub repo → *Actions → Build VoiceMate APK*
→ download artifact `voicemate-apk` (contains `app-release.apk`).

**Option B – your PC:** install Flutter + Android Studio, then
```
cd app
./build_apk.sh        # (Windows: use Git Bash / WSL)
```
Output: `app/build/app/outputs/flutter-apk/app-release.apk`. Copy to the phone and install.

## 2. Run the federated server
```
cd server
pip install -r requirements.txt
MIN_CLIENTS=2 VOICEMATE_API_KEY=changeme python app.py     # dashboard on :8080
python simulate_clients.py                                 # optional protocol self-test
```
In the app → **Federated** tab: set `http://<PC-LAN-IP>:8080` (emulator: `http://10.0.2.2:8080`) and the API key,
then tap *Train locally & join federated round*. When `MIN_CLIENTS` phones have uploaded, the server runs FedAvg
and every client downloads the new global model.

## Notes / deviations from the report
* The report mentions TensorFlow Lite + Flower. A trainable on-device model is needed for federated training, so the
  same model family (softmax regression on hashed n-grams) is implemented natively in Dart and mirrored in Python.
  The server speaks a small REST/JSON protocol (the report lists REST/HTTP) instead of Flower's gRPC; the FedAvg maths is identical.
* Calls/SMS: the app places the call (or opens the dialer if CALL_PHONE is denied) and *prepares* the SMS in your SMS app, as in FR-03.
* `usesCleartextTraffic` is on so the prototype works over plain HTTP on a LAN; put the server behind HTTPS for real use.
