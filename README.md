# SkinSense: on-device skin lesion classification app

SkinSense is an educational Android app that takes a close-up photo of a skin lesion and shows which of seven lesion categories it most resembles, with a score, a risk level and simple advice. The model runs **on the phone** (TensorFlow Lite), so no photo is uploaded.

> **Educational project. SkinSense is not a medical device and does not provide a diagnosis.** If a spot is new, changing, bleeding or worrying you, see a qualified dermatologist.

Deep Learning course project, Sukkur IBA University. Team: Farah Khatoon, Muskan.

## Download

Get the latest `SkinSense.apk` from the **Releases** page of this repository, open it on an Android phone and allow installation from unknown sources when asked.

## What the app does

- **Scan:** take a photo or choose one from the gallery, then drag and zoom to frame the lesion in a square.
- **Result:** closest lesion category, score, colour-coded risk level, short advice, and the scores of all 7 categories.
- **Safeguards:** a skin-colour check ("No skin detected"), a confidence gate ("No clear lesion pattern" when the top score is below 0.5), a low-score warning (below 60%), and no "healthy skin" verdict.
- **History:** results (category, score, time) are stored on the phone only and can be cleared.
- **About:** how it works, team, contact, privacy, limitations and disclaimer.

## Categories (HAM10000)

Actinic keratoses (akiec), Basal cell carcinoma (bcc), Benign keratosis-like lesions (bkl), Dermatofibroma (df), Melanoma (mel), Melanocytic nevi (nv), Vascular lesions (vasc).

## How it works

1. Training (Google Colab): HAM10000 images are centre-cropped to a square, resized to 128x128 and scaled to 0..1. The data are split **by lesion** (70% train / 15% validation / 15% test, seed 42) so that photos of the same lesion never appear in different splits.
2. Class weights and augmentation (flips, 90-degree rotations, random crops, brightness, contrast, saturation) are used on the training set.
3. Three approaches are compared on the same test set: a majority-class rule and logistic regression (baselines), our CNN (Conv2D, ReLU, BatchNorm, MaxPool blocks) and a MobileNetV2 transfer-learning model. The model is selected by **validation** macro-F1. MobileNetV2 was selected.
4. The selected model is converted to TensorFlow Lite (`assets/skin_model.tflite`) and shipped inside the Flutter app.

## Results (test split, 1,527 images, selected MobileNetV2 model)

| Measure | Value |
|---|---|
| Accuracy | 64.7% |
| Macro-F1 | 50.9% |
| Balanced accuracy | 67.2% |
| Melanoma recall | 44.1% (82 of 186) |
| Dermatofibroma precision | 10.0% (8 of 80 predictions) |

For comparison, always answering "nevus" gives 66.5% accuracy but only 11.4% macro-F1 and 14.3% balanced accuracy on the same test set. The model misses more than half of the melanomas and over-predicts dermatofibroma, so it must never be used to rule out any condition. The full confusion matrix and metrics are in `training/` (see below).

## Repository structure

```
lib/main.dart                  the whole app (screens, preprocessing, TFLite inference, rules)
assets/skin_model.tflite       the trained model
assets/icon.png                launcher icon
assets/team/                   team photos shown on the About page
pubspec.yaml                   Flutter dependencies and assets
android/                       Android project files
.github/workflows/build.yml    cloud build: builds the APK when a version tag is pushed
training/                      training notebook and results


## Build the app from source

Requirements: Flutter SDK, Android SDK, Java 17 or newer.

```bash
git clone https://github.com/Farahkhatoon/skin-lesion-app.git
cd skin-lesion-app
flutter pub get
flutter run                       # on a connected Android phone
flutter build apk --release       # build/app/outputs/flutter-apk/app-release.apk
```

Cloud build: push a version tag and GitHub Actions publishes a Release with `SkinSense.apk`.

```bash
git tag v1.3.2
git push origin v1.3.2
```

## Retrain the model

1. Open `training/SkinSense_training.ipynb` in Google Colab and choose **Runtime, Change runtime type, T4 GPU**.
2. Create a Kaggle API key (`kaggle.json`) and upload it when the download cell asks for it. The notebook downloads the HAM10000 dataset from Kaggle (`kmader/skin-cancer-mnist-ham10000`).
3. Run all cells. The notebook trains the baselines, the CNN and MobileNetV2, selects the best model by validation macro-F1, evaluates it on the test split, exports `skin_model.tflite` and saves `metrics.json`, `confusion_matrix.png` and `training_curves.png` in `skinsense_outputs.zip`.
4. Copy `skin_model.tflite` into `assets/`. The class order is `akiec, bcc, bkl, df, mel, nv, vasc` (see `classes` in `lib/main.dart`).

## Limitations

- Trained on dermatoscopic images; ordinary phone photos look different, so results can be unreliable.
- Only the 7 HAM10000 categories exist. Conditions such as acne or freckles can still get a confident wrong answer, and the app cannot say that skin is healthy.
- HAM10000 comes from clinics in Austria and Australia, so darker skin tones are likely under-represented.
- Scores are not calibrated probabilities. The app was not clinically validated.

## Credits

- Dataset: P. Tschandl, C. Rosendahl, H. Kittler, "The HAM10000 dataset, a large collection of multi-source dermatoscopic images of common pigmented skin lesions", Scientific Data 5, 180161 (2018).
- MobileNetV2: M. Sandler et al., CVPR 2018 (ImageNet pre-trained weights).
- Our first prototype used the open-source DermScan-AI project by hyk4ll (https://github.com/hyk4ll/DermScan-AI); the final model in this repository was trained by our team.
- Built with TensorFlow, Keras, scikit-learn, Flutter, tflite_flutter and GitHub Actions.

## Contact

farahkhatoon47@gmail.com