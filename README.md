# Kerlip 0.3.0 Beta

Move the MacBook pointer with small head movements, fine-tune your aim with your eyes and blink deliberately to click. Kerlip is a native SwiftUI and AppKit experiment for **macOS 14 or later**. The Universal app supports Apple silicon and Intel and uses the built-in camera and display.

[Download for Mac](https://syizzstudio.com/kerlip/) · [Panduan Bahasa Melayu](PANDUAN.md) · [Setup help](https://syizzstudio.com/kerlip/#guide) · [Source on GitHub](https://github.com/syis14/Kerlip)

[![Kerlip dashboard showing the camera preview, calibration choices and movement controls](https://syizzstudio.com/kerlip/home.jpg)](https://syizzstudio.com/kerlip/home.jpg)

> **Move the trackpad to pause live control.** You can also close both eyes for 1.2 seconds or use **Control + Option + K** when available. This beta can misread movements, blinks and turns. Save your work and try the practice targets before using it in other apps.

## First session

1. Quit older copies of Kerlip. Open the downloaded disk image, drag Kerlip to Applications, eject the image and launch the installed copy. The beta is signed locally and has no Apple notarization. If macOS blocks it, check the download source and [Apple's guidance](https://support.apple.com/en-us/102445). Stop if you see a malware or damage warning.
2. The controls are in Malay. Leave **Gabungan** (Hybrid) and **5 titik** selected. Choose **Hidupkan kamera** and allow camera access. If needed, press **Mula kalibrasi**.
3. Sit comfortably. Follow each blue dot with your eyes and a small turn or nod of your head. Wait for the ring to fill before moving to the next dot. In **Mod latihan**, try the targets and blink commands. Practice keeps the Mac pointer still and simulates switching.
4. Choose **Selesai** or press **Esc**. Select **Benarkan kawalan** if prompted. Only grant [Accessibility access](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac) to a copy you trust. This permission lets Kerlip control other apps.
5. Choose **Aktifkan kursor** and release the trackpad. Use the eye icon in the menu bar to return to Kerlip. Choose **?** for help. Pausing keeps the camera active. **Matikan kamera** ends capture and clears all session calibrations.

## Calibration and movement

| Mode | How to use it |
| --- | --- |
| **Gabungan · 1 titik** | Look at the center to establish a neutral pose. Use this for a quick start. |
| **Gabungan · 5 titik** (default) | Look at the center and four corners. Kerlip learns how far you naturally turn and look. |
| **Gabungan · 9 titik** | Follow a full grid for additional samples along the edges. |
| **Terus** / **Arah** | Keep your head steady for nine-point eye calibration. Terus points directly at your estimated gaze. Arah moves in the direction you look until you look back at the center. |

If you shift in your seat, choose **Pusatkan** in Hybrid or press **Space** during Hybrid practice. This updates the neutral position and keeps the learned movement scale. To repeat all points, choose **Kalibrasi semula** from the panel or eye menu, or press **⌘R** while Kerlip is active. **Esc** cancels recalibration and retains the previous profile.

- Raise **Kelancaran** to reduce jitter. Lower it for faster response.
- Raise **Kepekaan** if you cannot reach the edges. Lower it if you overshoot.
- Lower **Bantuan mata** from 40% if eye movement makes aiming unstable. At 0%, head movements steer the pointer and blink commands remain available.

## Clicks and switching

With **Klik dengan kelipan** on, close both eyes for about **0.4 seconds**, then reopen them. The default range is 280–880 ms. Start another deliberate blink within **550 ms** of reopening for a double-click. The pointer briefly holds its position while waiting. Raise **Tempoh minimum** if ordinary blinks trigger clicks.

**Pusing kepala** is off by default. Enable it to switch with a wider turn. Start facing the screen, keep both eyes open, turn about **22°** left or right, hold for **0.5 seconds**, then face the center again within **2.5 seconds** of starting the turn. Switching happens on return. Left goes back and right goes forward.

- **Desktop** (default) switches [macOS Spaces](https://support.apple.com/guide/mac-help/work-in-multiple-spaces-mh14112/mac), like a three-finger swipe. Set up at least two Spaces, which can include a full-screen app. Verify that **Control + ←** and **Control + →** work in Mission Control keyboard shortcuts.
- **Tetingkap** cycles through eligible windows on the current desktop. Try two standard, unminimized windows.

### If only the practice dot moves

Exit practice and press **Aktifkan kursor**. If **Buka Accessibility** remains after an update or rebuild, macOS may still have permission for an older copy. Quit Kerlip and keep one installed copy. In **System Settings → Privacy & Security → Accessibility** (or **Device Control and Data Access**), remove only the stale Kerlip entry with **−**. Add the current installed app with **+**, enable access if you trust it and reopen Kerlip.

## Build and test

Use a Mac with full Xcode selected for command-line tools. The converted model, icon and notices are included. Run these from the repository root. Explicitly invoking Bash also works when a browser upload lost the scripts' executable bits.

```sh
bash test.sh
bash build.sh
open build/Kerlip.app
```

To create an installer, quit the test copy and run the packaging script. It rebuilds the app, verifies both architectures and writes `build/Kerlip-Universal.dmg`, with a ZIP fallback if disk image creation or verification fails.

```sh
bash package.sh
```

For a personal install, `bash build.sh "$HOME/Applications"` replaces the matching Kerlip bundle in that directory. Quit the old copy first. Ad hoc signing may require permission renewal after a rebuild.

The test suite uses synthetic inputs to exercise calibration, tracking geometry, blink timing, head turns, window selection and session transitions. Optionally run `bash test.sh /absolute/path/to/portrait.jpg` to check the Vision and Core ML pipeline with a local upright portrait. These checks cannot establish real-world gaze accuracy, physical blink recognition or how macOS will deliver events on a particular Mac.

## Tracking and privacy

The camera starts off. AVFoundation supplies frames, Vision locates the face and Core ML runs [MediaPipe Face Mesh V2](https://storage.googleapis.com/mediapipe-assets/Model%20Card%20MediaPipe%20Face%20Mesh%20V2.pdf). Hybrid combines relative landmark depth, nose position, face movement and iris position. It estimates changes in viewing distance from the apparent eye-corner span, compensating for head rotation. The estimate is relative. Camera zoom, reflections, lighting and posture can affect it.

The app processes images and calibration in memory on the Mac. It does not record or upload them. The website's installer registration is separate from camera tracking.

## Personal use and model notices

Kerlip is free for personal use, including personal builds from this source. The beta is provided without warranty.

The bundled model is a Core ML conversion of Google's MediaPipe Face Landmarker component. Its attribution and Apache License 2.0 are in [NOTICE.txt](Resources/NOTICE.txt) and [Apache-2.0.txt](Resources/Apache-2.0.txt). These notices apply to the model. To reproduce the conversion, see [Tools/convert.py](Tools/convert.py) and the original [Face Landmarker bundle](https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task).
